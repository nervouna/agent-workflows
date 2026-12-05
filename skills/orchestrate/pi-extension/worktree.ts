import * as crypto from "node:crypto";
import * as fs from "node:fs";
import * as path from "node:path";
import { LONG_TIMEOUT_MS, QUICK_TIMEOUT_MS } from "./commands.ts";
import { execCommand } from "./helpers.mjs";

export const DEFAULT_BASE_REF = "origin/main";

export interface WorktreeEntry {
	path: string;
	branch?: string;
	head?: string;
	isMain: boolean;
	locked?: string;
	prunable: boolean;
}

export interface EnsureWorktreeOptions {
	cwd: string;
	branch?: string;
	worktreePath?: string;
	baseRef?: string;
	signal?: AbortSignal;
}

export interface EnsureWorktreeResult {
	worktreePath: string;
	branch?: string;
	repoRoot: string;
	created: boolean;
}

export interface RemoveWorktreeOptions {
	cwd: string;
	worktreePath: string;
	force: boolean;
	signal?: AbortSignal;
}

export interface BranchDeletionVerdict {
	safe: boolean;
	missing?: boolean;
	reason: string;
}

export function stripLeadingAt(rawPath: string): string {
	return rawPath.startsWith("@") ? rawPath.slice(1) : rawPath;
}

export function canonicalizePath(targetPath: string): string {
	const resolved = path.resolve(targetPath);
	try {
		return fs.realpathSync(resolved);
	} catch {
		const parent = path.dirname(resolved);
		try {
			return path.join(fs.realpathSync(parent), path.basename(resolved));
		} catch {
			return resolved;
		}
	}
}

export function sanitizeSegment(raw: string): string {
	const replaced = raw.trim().replace(/[^A-Za-z0-9._-]+/g, "-");
	const trimmed = replaced.replace(/^[^A-Za-z0-9]+|[^A-Za-z0-9]+$/g, "");
	return trimmed || "worker";
}

export function isProtectedBranch(branch: string): boolean {
	return branch === "main" || branch === "master";
}

async function runGit(
	args: string[],
	cwd: string,
	signal?: AbortSignal,
	timeout = QUICK_TIMEOUT_MS,
): Promise<{ stdout: string; stderr: string; code: number }> {
	const result = await execCommand("git", args, { cwd, signal, timeout });
	const stderr = result.stderr.trim();
	if (result.killed) {
		return { stdout: result.stdout.trim(), stderr: stderr || `git ${args[0]} timed out after ${timeout / 1000}s`, code: result.code || 124 };
	}
	return { stdout: result.stdout.trim(), stderr, code: result.code };
}

export async function findRepoRoot(cwd: string, signal?: AbortSignal): Promise<string> {
	const result = await runGit(["rev-parse", "--show-toplevel"], cwd, signal);
	if (result.code !== 0 || !result.stdout) {
		throw new Error(`Not inside a git repository (${cwd}): ${result.stderr || "git rev-parse failed"}`);
	}
	return canonicalizePath(result.stdout);
}

export function parseWorktreeList(output: string): WorktreeEntry[] {
	const entries: WorktreeEntry[] = [];
	let current: Omit<WorktreeEntry, "isMain"> | undefined;
	const flush = () => {
		if (!current) return;
		entries.push({ ...current, isMain: entries.length === 0 });
		current = undefined;
	};
	for (const rawLine of output.split("\n")) {
		const line = rawLine.trim();
		if (!line) {
			flush();
		} else if (line.startsWith("worktree ")) {
			flush();
			current = { path: canonicalizePath(line.slice("worktree ".length)), prunable: false };
		} else if (!current) {
			continue;
		} else if (line.startsWith("HEAD ")) {
			current.head = line.slice("HEAD ".length);
		} else if (line.startsWith("branch refs/heads/")) {
			current.branch = line.slice("branch refs/heads/".length);
		} else if (line === "locked" || line.startsWith("locked ")) {
			current.locked = line.slice("locked".length).trim() || "locked";
		} else if (line === "prunable" || line.startsWith("prunable ")) {
			current.prunable = true;
		}
	}
	flush();
	return entries;
}

export async function listWorktrees(cwd: string, signal?: AbortSignal): Promise<WorktreeEntry[]> {
	const result = await runGit(["worktree", "list", "--porcelain"], cwd, signal);
	if (result.code !== 0) {
		throw new Error(`Failed to list git worktrees: ${result.stderr || `exit ${result.code}`}`);
	}
	return parseWorktreeList(result.stdout);
}

// Why an existing directory cannot host a worker, or undefined when it can.
export function existingWorktreeProblem(options: {
	targetPath: string;
	toplevel?: string;
	entry?: WorktreeEntry;
	branch?: string;
	currentBranch?: string;
}): string | undefined {
	const { targetPath, toplevel, entry, branch, currentBranch } = options;
	if (!toplevel) return `Path exists but is not a git worktree: ${targetPath}`;
	if (toplevel !== targetPath) return `${targetPath} is inside the work tree ${toplevel}; pass the worktree's top-level directory.`;
	if (!entry) return `${targetPath} is not a worktree of this repository.`;
	if (entry.isMain) return `Refusing to use the main checkout ${targetPath}; each worker needs its own linked worktree.`;
	if (entry.locked || entry.prunable) {
		return `Worktree ${targetPath} is ${entry.locked ? `locked (${entry.locked})` : "prunable"}; an interrupted git worktree add leaves it so. Inspect it, remove it with git worktree remove --force --force, and retry.`;
	}
	if (!entry.head) return `Worktree ${targetPath} has no valid HEAD.`;
	if (branch && currentBranch !== branch) {
		return `Existing worktree at ${targetPath} is on ${currentBranch ? `branch "${currentBranch}"` : "a detached HEAD"}, expected "${branch}".`;
	}
	return undefined;
}

// Undo a `git worktree add` that failed or timed out, for a path that did not exist before.
export async function cleanupFailedWorktreeAdd(options: {
	repoRoot: string;
	worktreePath: string;
	newBranch?: string;
	baseCommit?: string;
}): Promise<string[]> {
	const { repoRoot, worktreePath, newBranch, baseCommit } = options;
	const notes: string[] = [];
	await runGit(["worktree", "remove", "--force", "--force", worktreePath], repoRoot);
	if (fs.existsSync(worktreePath)) fs.rmSync(worktreePath, { recursive: true, force: true });
	await runGit(["worktree", "prune"], repoRoot);
	notes.push(`Removed the partial worktree at ${worktreePath}.`);
	if (newBranch && baseCommit) {
		const tip = await runGit(["rev-parse", "--verify", "--quiet", `refs/heads/${newBranch}`], repoRoot);
		if (tip.code === 0 && tip.stdout === baseCommit) {
			const deleted = await runGit(["branch", "-D", "--", newBranch], repoRoot);
			if (deleted.code === 0) notes.push(`Deleted the new branch ${newBranch}.`);
		}
	}
	return notes;
}

export async function ensureWorktree(options: EnsureWorktreeOptions): Promise<EnsureWorktreeResult> {
	const { signal } = options;
	const repoRoot = await findRepoRoot(options.cwd, signal);
	const repoName = path.basename(repoRoot);
	const branch = options.branch?.trim() || undefined;
	const baseRef = options.baseRef?.trim() || DEFAULT_BASE_REF;

	let resolvedPath: string;
	if (options.worktreePath?.trim()) {
		resolvedPath = canonicalizePath(path.resolve(options.cwd, stripLeadingAt(options.worktreePath.trim())));
	} else {
		if (!branch) {
			throw new Error("Provide either branch or an existing worktreePath.");
		}
		resolvedPath = canonicalizePath(path.resolve(repoRoot, "..", `${repoName}-worktrees`, sanitizeSegment(branch)));
	}

	if (fs.existsSync(resolvedPath)) {
		const toplevel = await runGit(["rev-parse", "--show-toplevel"], resolvedPath, signal);
		const worktrees = await listWorktrees(repoRoot, signal);
		const current = await runGit(["branch", "--show-current"], resolvedPath, signal);
		const currentBranch = current.code === 0 && current.stdout ? current.stdout : undefined;
		const problem = existingWorktreeProblem({
			targetPath: resolvedPath,
			toplevel: toplevel.code === 0 && toplevel.stdout ? canonicalizePath(toplevel.stdout) : undefined,
			entry: worktrees.find((entry) => entry.path === resolvedPath),
			branch,
			currentBranch,
		});
		if (problem) throw new Error(problem);
		return { worktreePath: resolvedPath, branch: currentBranch, repoRoot, created: false };
	}

	if (!branch) {
		throw new Error(`Worktree path does not exist (${resolvedPath}); provide branch to create it.`);
	}

	fs.mkdirSync(path.dirname(resolvedPath), { recursive: true });
	const branchExists = await runGit(["show-ref", "--verify", "--quiet", `refs/heads/${branch}`], repoRoot, signal);

	let add: { stderr: string; code: number };
	let newBranch: string | undefined;
	let baseCommit: string | undefined;
	if (branchExists.code === 0) {
		add = await runGit(["worktree", "add", resolvedPath, branch], repoRoot, signal, LONG_TIMEOUT_MS);
	} else {
		const baseCheck = await runGit(["rev-parse", "--verify", "--quiet", `${baseRef}^{commit}`], repoRoot, signal);
		if (baseCheck.code !== 0) {
			throw new Error(`Base ref "${baseRef}" was not found. Run git fetch or pass an explicit baseRef.`);
		}
		baseCommit = baseCheck.stdout;
		newBranch = branch;
		add = await runGit(["worktree", "add", "-b", branch, resolvedPath, baseRef], repoRoot, signal, LONG_TIMEOUT_MS);
	}
	if (add.code !== 0) {
		const notes = await cleanupFailedWorktreeAdd({ repoRoot, worktreePath: resolvedPath, newBranch, baseCommit })
			.catch((error: unknown) => [`Cleanup failed: ${String(error)}`]);
		const action = newBranch ? `create worktree for branch "${branch}" from "${baseRef}"` : `attach worktree for existing branch "${branch}"`;
		throw new Error(`Failed to ${action}: ${add.stderr || `exit ${add.code}`}. ${notes.join(" ")}`);
	}

	return { worktreePath: resolvedPath, branch, repoRoot, created: true };
}

// Pi loads extensions, MCP servers, settings and skills from the worker's .pi and .agents/skills
// (and .agents/skills from ancestor directories) only with project trust. --approve trusts whatever
// is there when the worker starts, so it may only vouch for what the user trusted: the base ref's
// copy. The files on disk are hashed and compared with the base commit's tree, so index flags
// (assume-unchanged, skip-worktree), fsmonitor and clean filters cannot hide a change. Symlinks
// are followed and their targets compared too; a target outside the worktree is refused. This holds
// against files a worker writes; a worker that rewrites refs or the user's Pi config could bypass
// any local check, and project trust is not a boundary against the agent itself (Pi's
// docs/security.md).
export const TRUST_GATED_PATHS = [".pi", ".agents/skills"];
// Pi installs a project's declared packages here (each with its own "*" .gitignore). They are
// caches of .pi/settings.json, which is compared, so they are removed rather than compared.
export const PI_PACKAGE_CACHES = [".pi/npm", ".pi/git"];

export interface ProjectResourceCheck {
	changed: string[];
	packageCaches: string[];
}

async function gitOrThrow(args: string[], cwd: string, signal?: AbortSignal): Promise<string> {
	const result = await runGit(["--no-replace-objects", ...args], cwd, signal);
	if (result.code !== 0) throw new Error(`git ${args[0]} failed in ${cwd}: ${result.stderr || `exit ${result.code}`}`);
	return result.stdout;
}

export async function unapprovedProjectResources(options: {
	worktreePath: string;
	repoRoot: string;
	baseRef?: string;
	signal?: AbortSignal;
}): Promise<ProjectResourceCheck> {
	const { worktreePath, signal } = options;
	const baseRef = options.baseRef?.trim() || DEFAULT_BASE_REF;
	const base = await runGit(["--no-replace-objects", "merge-base", "HEAD", baseRef], worktreePath, signal);
	if (base.code !== 0 || !base.stdout) {
		throw new Error(`Cannot compare ${worktreePath} with "${baseRef}": ${base.stderr || "no merge base"}.`);
	}
	const format = (await runGit(["rev-parse", "--show-object-format"], worktreePath, signal)).stdout || "sha1";
	const expected = new Map<string, { kind: string; oid: string }>();
	const objectId = (bytes: Buffer) =>
		crypto.createHash(format).update(`blob ${bytes.length}\0`).update(bytes).digest("hex");
	const actual = new Map<string, { kind: string; oid: string }>();
	const packageCaches: string[] = [];
	const outside: string[] = [];
	const root = canonicalizePath(worktreePath);
	const scanned: string[] = [];
	const covered = (rel: string) => scanned.some((prefix) => rel === prefix || rel.startsWith(`${prefix}/`));
	const queue = [...TRUST_GATED_PATHS];
	const walk = (rel: string) => {
		const abs = path.join(root, rel);
		let stat: fs.Stats;
		try {
			stat = fs.lstatSync(abs);
		} catch {
			return;
		}
		if (stat.isSymbolicLink()) {
			actual.set(rel, { kind: "link", oid: objectId(fs.readlinkSync(abs, { encoding: "buffer" })) });
			// Pi reads the target, so the target is compared too, wherever in the worktree it is.
			let target: string;
			try {
				target = fs.realpathSync(abs);
			} catch {
				return; // dangling: Pi reads nothing through it
			}
			const relTarget = path.relative(root, target);
			if (!relTarget || relTarget.startsWith("..") || path.isAbsolute(relTarget)) {
				outside.push(`${rel} -> ${target} (outside what the base ref can vouch for)`);
			} else {
				queue.push(relTarget.split(path.sep).join("/"));
			}
		} else if (stat.isDirectory()) {
			if (PI_PACKAGE_CACHES.includes(rel) && ![...expected.keys()].some((key) => key.startsWith(`${rel}/`))) {
				packageCaches.push(rel);
				return;
			}
			for (const name of fs.readdirSync(abs).sort()) walk(path.posix.join(rel, name));
		} else if (stat.isFile()) {
			actual.set(rel, { kind: "file", oid: objectId(fs.readFileSync(abs)) });
		} else {
			actual.set(rel, { kind: "special", oid: "" });
		}
	};
	while (queue.length) {
		const batch = [...new Set(queue.splice(0))].filter((rel) => !covered(rel));
		if (!batch.length) continue;
		const pathspecs = batch.map((rel) => `:(literal)${rel}`);
		const tree = await gitOrThrow(["ls-tree", "-r", "-z", "--full-tree", base.stdout, "--", ...pathspecs], worktreePath, signal);
		for (const record of tree.split("\0")) {
			const tab = record.indexOf("\t");
			if (tab < 0) continue;
			const [mode, type, oid] = record.slice(0, tab).split(" ");
			const kind = type !== "blob" ? type : mode === "120000" ? "link" : "file";
			expected.set(record.slice(tab + 1), { kind, oid });
		}
		scanned.push(...batch);
		for (const rel of batch) walk(rel);
	}

	const changed = new Set<string>();
	for (const [rel, want] of expected) {
		const have = actual.get(rel);
		if (!have || have.kind !== want.kind || have.oid !== want.oid) changed.add(rel);
	}
	for (const rel of actual.keys()) if (!expected.has(rel)) changed.add(rel);
	for (const link of outside) changed.add(link);

	// Ancestors the main checkout shares were trusted along with it; the worktree parent was not.
	const repoAncestors = new Set<string>();
	for (let dir = canonicalizePath(options.repoRoot); ; dir = path.dirname(dir)) {
		repoAncestors.add(dir);
		if (path.dirname(dir) === dir) break;
	}
	for (let dir = path.dirname(canonicalizePath(worktreePath)); !repoAncestors.has(dir); dir = path.dirname(dir)) {
		const skills = path.join(dir, ".agents", "skills");
		if (fs.existsSync(skills)) changed.add(skills);
		if (path.dirname(dir) === dir) break;
	}
	return { changed: [...changed].sort(), packageCaches };
}

export async function removeWorktree(options: RemoveWorktreeOptions): Promise<{ worktreePath: string; branch?: string }> {
	const repoRoot = await findRepoRoot(options.cwd, options.signal);
	const targetPath = canonicalizePath(path.resolve(options.cwd, stripLeadingAt(options.worktreePath)));
	const currentCwd = canonicalizePath(options.cwd);
	const worktrees = await listWorktrees(repoRoot, options.signal);
	const matched = worktrees.find((entry) => entry.path === targetPath);

	if (!matched) {
		throw new Error(`Path is not a registered git worktree: ${targetPath}`);
	}
	if (matched.isMain) {
		throw new Error(`Refusing to remove the main repository worktree: ${targetPath}`);
	}
	if (currentCwd === targetPath || currentCwd.startsWith(`${targetPath}${path.sep}`)) {
		throw new Error(`Refusing to remove the current working directory worktree: ${targetPath}`);
	}

	const removeArgs = ["worktree", "remove"];
	if (options.force) removeArgs.push("--force");
	removeArgs.push(targetPath);
	const removeResult = await runGit(removeArgs, repoRoot, options.signal, LONG_TIMEOUT_MS);
	if (removeResult.code !== 0) {
		throw new Error(`Failed to remove worktree ${targetPath}: ${removeResult.stderr || `exit ${removeResult.code}`}`);
	}
	return { worktreePath: targetPath, branch: matched.branch };
}

// A local branch may be deleted when its tip is on a remote-tracking ref, or is (or is contained
// in) the head of a merged PR: a squash merge leaves the tip off main, and --delete-branch plus a
// prune removes the remote-tracking ref.
export async function assessBranchDeletion(options: {
	repoRoot: string;
	branch: string;
	mergedPrHeads: () => Promise<string[]>;
	signal?: AbortSignal;
}): Promise<BranchDeletionVerdict> {
	const { repoRoot, branch, signal } = options;
	if (isProtectedBranch(branch)) return { safe: false, reason: `Refusing to delete protected branch "${branch}".` };
	const tip = await runGit(["rev-parse", "--verify", "--quiet", `refs/heads/${branch}^{commit}`], repoRoot, signal);
	if (tip.code !== 0 || !tip.stdout) return { safe: true, missing: true, reason: `No local branch ${branch}.` };
	const remotes = await runGit(["for-each-ref", "--contains", tip.stdout, "--format=%(refname)", "refs/remotes"], repoRoot, signal);
	if (remotes.code === 0 && remotes.stdout) {
		return { safe: true, reason: `${branch} is contained in ${remotes.stdout.split("\n")[0]}.` };
	}
	let heads: string[];
	try {
		heads = await options.mergedPrHeads();
	} catch (error) {
		return { safe: false, reason: `${branch} is on no remote, and merged PRs could not be checked: ${String(error)}` };
	}
	for (const head of heads) {
		if (head === tip.stdout) return { safe: true, reason: `${branch} is the head of a merged PR.` };
		const ancestor = await runGit(["merge-base", "--is-ancestor", tip.stdout, head], repoRoot, signal);
		if (ancestor.code === 0) return { safe: true, reason: `${branch} is contained in the head of a merged PR.` };
	}
	const count = await runGit(["rev-list", "--count", tip.stdout, "--not", "--remotes"], repoRoot, signal);
	return {
		safe: false,
		reason: `${branch} has ${count.code === 0 ? count.stdout : "some"} commit(s) that are on no remote and in no merged PR.`,
	};
}

export async function deleteLocalBranch(repoRoot: string, branch: string, signal?: AbortSignal): Promise<void> {
	if (isProtectedBranch(branch)) throw new Error(`Refusing to delete protected branch "${branch}".`);
	const result = await runGit(["branch", "-D", "--", branch], repoRoot, signal);
	if (result.code !== 0) throw new Error(`Could not delete branch ${branch}: ${result.stderr || `exit ${result.code}`}`);
}
