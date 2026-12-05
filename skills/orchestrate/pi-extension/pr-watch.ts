import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { type Static, Type } from "typebox";
import { type Commands, commandRunner, githubApi, type Repository, resolveRepository } from "./commands.ts";
import {
	ciStatusFromChecks,
	createPrWatchState,
	createReviewRounds,
	gateOutcome,
	getProcessRegistry,
	parseCodexReview,
	prShaKey,
	resolveReactionSince,
} from "./helpers.mjs";

const WatchParams = Type.Object({
	prNumber: Type.Integer({ minimum: 1 }),
	repo: Type.Optional(Type.String({ description: "GitHub OWNER/REPO or HOST/OWNER/REPO; defaults to the current repo" })),
	commitSha: Type.Optional(Type.String({ pattern: "^[0-9a-fA-F]{7,40}$", description: "Current PR head SHA; defaults to the head when the watch starts" })),
	waitForCI: Type.Optional(Type.Boolean({ default: true, description: "Wait for CI checks. Pass false on repositories without CI; a skipped gate counts as passed." })),
	waitForCodex: Type.Optional(Type.Boolean({ default: true, description: "Wait for a Codex review. Pass false on repositories that do not use Codex review." })),
	requestCodexReview: Type.Optional(Type.Boolean({ default: false })),
	maxReviewRounds: Type.Optional(Type.Integer({ minimum: 1, default: 2 })),
	noChecksGraceSeconds: Type.Optional(
		Type.Number({
			minimum: 0,
			maximum: 3600,
			default: 90,
			description: "How long zero reported CI checks count as not registered yet; after that CI is 'none' and the watch settles without passing.",
		}),
	),
	pollIntervalSeconds: Type.Optional(Type.Number({ minimum: 1, maximum: 86_400, default: 15 })),
	timeoutSeconds: Type.Optional(Type.Number({ minimum: 1, maximum: 86_400, default: 600 })),
});

interface Check {
	bucket: string;
	name: string;
	link: string;
}

interface GateResult {
	watchId: string;
	prNumber: number;
	commitSha?: string;
	repo?: string;
	ci: string;
	ciFailureTail?: string;
	codex: string;
	findings: ReturnType<typeof parseCodexReview>["findings"];
	reviewRound: number;
	maxReviewRounds: number;
	outcome?: string;
	gatesPassed?: boolean;
}

export type PrWatchItem =
	| { kind: "pr-entry"; customType: string; data: unknown }
	| { kind: "codex-passed"; repo: string; prNumber: number; sha: string }
	| { kind: "gate-result"; result: GateResult };

const ROUND_ENTRY = "orchestrate-pr-round";
const PASSED_ENTRY = "orchestrate-pr-passed";
const GATE_RESULT = "pr-gate-result";

async function readChecks(commands: Commands, pr: string, repo: string) {
	const result = await commands.run("gh", ["pr", "checks", pr, "--repo", repo, "--json", "bucket,name,link"]);
	if (!result.killed && !result.truncated) {
		if (result.stdout.trim().startsWith("[")) return JSON.parse(result.stdout) as Check[];
		if (/no checks reported/i.test(result.stderr)) return [];
	}
	throw new Error(`Could not read CI checks: ${result.stderr.trim().slice(-500) || `exit ${result.code}`}`);
}

async function checkFailureTail(commands: Commands, repo: string, checks: Check[]) {
	const tail = checks.slice(-5).map((check) => `${check.name}: ${check.bucket}${check.link ? ` (${check.link})` : ""}`);
	const action = checks.find((check) => /\/actions\/runs\/\d+/.test(check.link));
	const runId = action?.link.match(/\/actions\/runs\/(\d+)/)?.[1];
	if (runId) {
		const result = await commands.run("gh", ["run", "view", runId, "--repo", repo, "--log-failed"], { timeout: 8000 });
		if (result.code === 0 && result.stdout.trim()) tail.push(result.stdout.trim().split("\n").slice(-8).join("\n"));
	}
	return tail.join("\n").slice(-1800);
}

function formatResult(result: GateResult) {
	const lines = [
		`PR #${result.prNumber} (${result.repo ?? "repo unresolved"}, ${result.commitSha ?? "head unresolved"}): ${result.outcome}`,
		`CI: ${result.ci}; Codex: ${result.codex}; reviewRound: ${result.reviewRound} / ${result.maxReviewRounds}`,
		result.gatesPassed
			? "Every gate passed on this head; finalize_pr defaults to it."
			: "This head has not passed every gate; finalize_pr needs an explicit expectedHeadSha for it.",
	];
	if (result.ciFailureTail) lines.push(result.ciFailureTail);
	for (const finding of result.findings.slice(0, 8)) {
		lines.push(`- ${finding.path}:${finding.line ?? "?"} ${finding.severity}: ${finding.excerpt}`);
	}
	if (result.findings.length > 8) lines.push(`(${result.findings.length - 8} more inline findings)`);
	return lines.join("\n");
}

// Watches run on the process registry, so they survive /reload, /new, /resume and /fork; their
// results go to whichever session is active when they settle (see index.ts).
export function registerPrWatch(
	pi: ExtensionAPI,
	prWatchState: ReturnType<typeof createPrWatchState> = createPrWatchState(),
) {
	const registry = getProcessRegistry();
	const reviewRound = createReviewRounds();
	const recorded = new Set<string>();
	const requests = new Set<string>();
	const persistedCodexPassed = new Set<string>();
	const persistedGatesPassed = new Set<string>();

	interface RoundEntry {
		repo: string;
		prNumber: number;
		sha: string;
		requested: boolean;
	}
	interface PassedEntry {
		repo: string;
		prNumber: number;
		sha: string;
		codexPassed?: boolean;
		gatesPassed?: boolean;
	}
	const roundKey = (entry: RoundEntry) => `${entry.repo.toLowerCase()}#${entry.prNumber}@${entry.sha}`;

	pi.on("session_start", (_event, ctx) => {
		for (const entry of ctx.sessionManager.getEntries()) {
			if (entry.type !== "custom" || !entry.data) continue;
			if (entry.customType === ROUND_ENTRY) {
				const round = entry.data as RoundEntry;
				reviewRound(round.repo, round.prNumber, round.sha, Infinity);
				const key = roundKey(round);
				recorded.add(key);
				if (round.requested) requests.add(key);
				continue;
			}
			if (entry.customType === PASSED_ENTRY) {
				// Entries written before gatesPassed existed used `accepted`, which also covered heads
				// with Codex findings; they are not trusted.
				const passed = entry.data as PassedEntry;
				const shaKey = prShaKey(passed.repo, passed.prNumber, passed.sha);
				if (passed.codexPassed) {
					prWatchState.markCodexPassed(passed.repo, passed.prNumber, passed.sha);
					persistedCodexPassed.add(shaKey);
				}
				if (passed.gatesPassed) {
					prWatchState.markGatesPassedHead(passed.repo, passed.prNumber, passed.sha);
					persistedGatesPassed.add(shaKey);
				}
			}
		}
	});

	const recordCodexPassed = (repo: string, prNumber: number, sha: string) => {
		prWatchState.markCodexPassed(repo, prNumber, sha);
		const shaKey = prShaKey(repo, prNumber, sha);
		if (persistedCodexPassed.has(shaKey)) return;
		pi.appendEntry(PASSED_ENTRY, { repo, prNumber, sha, codexPassed: true });
		persistedCodexPassed.add(shaKey);
	};

	// Runs in the active session's instance, whichever instance started the watch.
	const handle = (item: PrWatchItem) => {
		switch (item.kind) {
			case "pr-entry":
				pi.appendEntry(item.customType, item.data);
				return;
			case "codex-passed":
				recordCodexPassed(item.repo, item.prNumber, item.sha);
				return;
			case "gate-result": {
				const { result } = item;
				if (result.gatesPassed && result.repo && result.commitSha) {
					prWatchState.markGatesPassedHead(result.repo, result.prNumber, result.commitSha);
					const shaKey = prShaKey(result.repo, result.prNumber, result.commitSha);
					if (!persistedGatesPassed.has(shaKey)) {
						pi.appendEntry(PASSED_ENTRY, {
							repo: result.repo,
							prNumber: result.prNumber,
							sha: result.commitSha,
							codexPassed: result.codex === "passed",
							gatesPassed: true,
						});
						persistedGatesPassed.add(shaKey);
					}
				}
				pi.sendMessage(
					{ customType: GATE_RESULT, content: formatResult(result), display: true, details: { ...result } },
					{ triggerTurn: true, deliverAs: "followUp" },
				);
			}
		}
	};

	const startWatch = (watchId: string, params: Static<typeof WatchParams>, cwd: string) => {
		const pr = String(params.prNumber);
		const startedAt = Date.now();
		const controller = new AbortController();
		const commands = commandRunner(cwd, controller.signal);
		const result: GateResult = {
			watchId, prNumber: params.prNumber, repo: params.repo, commitSha: params.commitSha,
			ci: (params.waitForCI ?? true) ? "pending" : "skipped",
			codex: (params.waitForCodex ?? true) ? "pending" : "skipped",
			findings: [], reviewRound: 0, maxReviewRounds: params.maxReviewRounds ?? 2,
		};
		let repo: Repository | undefined;
		let pollTimer: ReturnType<typeof setTimeout> | undefined;
		let deadlineTimer: ReturnType<typeof setTimeout> | undefined;
		let reactionSince = startedAt;

		const stop = () => {
			registry.watches.delete(watchId);
			clearTimeout(pollTimer);
			clearTimeout(deadlineTimer);
			controller.abort();
		};
		const finish = (outcome: string, gatesPassed = false) => {
			if (!registry.watches.has(watchId)) return;
			stop();
			result.outcome = outcome;
			result.gatesPassed = gatesPassed;
			registry.deliver({ kind: "gate-result", result: { ...result } });
		};
		const currentHead = async () => {
			const response = await commands.checked("gh", ["pr", "view", pr, "--repo", repo!.selector, "--json", "headRefOid"]);
			return JSON.parse(response).headRefOid as string;
		};
		const commitTimestamp = async (sha: string) => {
			try {
				const response = await commands.checked("gh", ["api", "--hostname", repo!.host, `repos/${repo!.name}/commits/${sha}`]);
				const data = JSON.parse(response) as { commit?: { committer?: { date?: string }; author?: { date?: string } } };
				const rawDate = data.commit?.committer?.date ?? data.commit?.author?.date;
				return rawDate ? Date.parse(rawDate) : Number.NaN;
			} catch {
				return Number.NaN;
			}
		};
		const initialize = async () => {
			repo = await resolveRepository(commands, params.repo);
			result.repo = repo.selector;
			const head = await currentHead();
			if (result.commitSha && !head.startsWith(result.commitSha.toLowerCase())) {
				throw new Error(`Requested commit is not the current PR head (${head}).`);
			}
			result.commitSha = head;
			if (result.codex === "skipped" && !params.requestCodexReview) return;
			const alreadyPassed = prWatchState.hasCodexPassed(repo.selector, params.prNumber, head);
			if (result.codex !== "skipped" && alreadyPassed) {
				result.codex = "passed";
			}
			const round = reviewRound(repo.selector, params.prNumber, head, result.maxReviewRounds);
			result.reviewRound = round.round;
			if (!round.allowed) {
				result.codex = "round limit exceeded";
				throw new Error("Codex review round limit exceeded.");
			}
			const entry: RoundEntry = { repo: repo.selector, prNumber: params.prNumber, sha: head, requested: false };
			const key = roundKey(entry);
			const shouldRequest = (params.requestCodexReview ?? false) && !requests.has(key) && !alreadyPassed;
			entry.requested = shouldRequest;
			if (!recorded.has(key) || entry.requested) {
				registry.deliver({ kind: "pr-entry", customType: ROUND_ENTRY, data: entry });
				recorded.add(key);
			}
			if (entry.requested) {
				requests.add(key);
				reactionSince = resolveReactionSince({
					requestCodexReview: true,
					requested: true,
					requestTimestampMs: Date.now(),
					startedAtMs: startedAt,
				});
				await commands.checked("gh", ["pr", "comment", pr, "--repo", repo.selector, "--body", "@codex review"]);
				return;
			}
			if (result.codex === "pending") {
				const commitTimestampMs = await commitTimestamp(head);
				reactionSince = resolveReactionSince({
					requestCodexReview: params.requestCodexReview ?? false,
					requested: false,
					commitTimestampMs,
					startedAtMs: startedAt,
				});
			}
		};
		const readCodex = async () => {
			const [comments, inline] = await Promise.allSettled([
				githubApi(commands, repo!, `issues/${pr}/comments`),
				githubApi(commands, repo!, `pulls/${pr}/comments`),
			]);
			if (comments.status === "rejected") throw comments.reason;
			if (inline.status === "rejected") throw inline.reason;
			const review = parseCodexReview(comments.value, inline.value, [], result.commitSha, reactionSince);
			if (review.status !== "pending") return review;
			const reactions = await githubApi(commands, repo!, `issues/${pr}/reactions`);
			return parseCodexReview(comments.value, inline.value, reactions, result.commitSha, reactionSince);
		};
		const readCI = async () => {
			const checks = await readChecks(commands, pr, repo!.selector);
			const status = ciStatusFromChecks(checks, {
				elapsedMs: Date.now() - startedAt,
				noChecksGraceMs: (params.noChecksGraceSeconds ?? 90) * 1000,
			});
			if (status !== "failed") return { status };
			const failures = checks.filter((check) => check.bucket === "fail" || check.bucket === "cancel");
			return { status, tail: await checkFailureTail(commands, repo!.selector, failures) };
		};
		const poll = async () => {
			if (!repo) await initialize();
			else if (await currentHead() !== result.commitSha) throw new Error("PR head changed; start a new watch for the new SHA.");
			const [ci, codex] = await Promise.allSettled([
				result.ci === "pending" ? readCI() : undefined,
				result.codex === "pending" ? readCodex() : undefined,
			]);
			if (await currentHead() !== result.commitSha) throw new Error("PR head changed during polling; the results were discarded.");
			if (ci.status === "fulfilled" && ci.value) {
				result.ci = ci.value.status;
				result.ciFailureTail = ci.value.tail;
			}
			if (codex.status === "fulfilled" && codex.value) {
				result.codex = codex.value.status;
				result.findings = codex.value.findings;
				if (codex.value.status === "passed" && result.commitSha) {
					registry.deliver({ kind: "codex-passed", repo: repo!.selector, prNumber: params.prNumber, sha: result.commitSha });
				}
			}
			if (ci.status === "rejected") {
				result.ci = "error";
				throw ci.reason;
			}
			if (codex.status === "rejected") {
				result.codex = "error";
				throw codex.reason;
			}
			const gate = gateOutcome(result.ci, result.codex);
			if (gate.settled) finish(gate.outcome!, gate.gatesPassed);
			else if (registry.watches.has(watchId)) schedule((params.pollIntervalSeconds ?? 15) * 1000);
		};
		const schedule = (delay: number) => {
			pollTimer = setTimeout(() => {
				registry.track(poll().catch((error: unknown) => {
					finish(error instanceof Error ? error.message : String(error));
				}));
			}, delay);
			pollTimer.unref();
		};

		registry.watches.set(watchId, { stop, prNumber: params.prNumber });
		deadlineTimer = setTimeout(() => finish("timed out"), (params.timeoutSeconds ?? 600) * 1000);
		deadlineTimer.unref();
		schedule(0);
	};

	pi.registerTool({
		name: "watch_pr",
		label: "Watch PR",
		description:
			"Watch a PR head for CI and Codex without blocking. Sends a pr-gate-result follow-up when the gates pass, fail, settle without passing (Codex findings, no CI checks), or time out.",
		parameters: WatchParams,
		async execute(_toolCallId, params, signal, _onUpdate, ctx) {
			signal?.throwIfAborted();
			const watchId = `pr-${params.prNumber}-watch-${++registry.watchSequence}`;
			startWatch(watchId, params, ctx.cwd);
			return { content: [{ type: "text", text: `Started ${watchId}. A pr-gate-result message will report the outcome.` }], details: { watchId } };
		},
	});

	const stopAll = async () => {
		for (const watch of registry.watches.values()) watch.stop();
		await registry.settle();
	};
	return { stopAll, handle };
}
