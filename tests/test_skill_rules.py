"""Portability rules for public skills: bash 3.2 scripts, no personal paths, no install paths."""

import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
SHELL_SHEBANG = re.compile(rb"^#!\s*(/usr/bin/env\s+)?(/bin/|/usr/bin/)?(ba)?sh\b")
# Features newer than bash 3.2, the bash macOS ships.
BASH4_FEATURES = {
    "associative array": re.compile(r"\b(declare|typeset|local)\s+-[a-zA-Z]*A"),
    "nameref": re.compile(r"\b(declare|typeset|local)\s+-[a-zA-Z]*n\b"),
    "mapfile/readarray": re.compile(r"(^|[;&|(\s])(mapfile|readarray)\s"),
    "case modification": re.compile(r"\$\{[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])?(,,?|\^\^?)[^}]*\}"),
    "parameter transformation": re.compile(r"\$\{[A-Za-z_][A-Za-z0-9_]*@[QEPAaKk]\}"),
    "coproc": re.compile(r"(^|[;&|\s])coproc\s"),
    "&>> or |&": re.compile(r"&>>|[^|]\|&"),
}
# A home folder with a real-looking user name, on macOS or Linux.
PERSONAL_PATH = re.compile(
    r"/Users/(?!<|\$|you\b|user\b|me\b)[A-Za-z0-9._-]+|/home/[a-z][a-z0-9_-]{2,}/"
)
# A bundled script reached through one agent's install folder instead of the skill folder.
INSTALL_PATH_SCRIPT = re.compile(
    r"(~|\$HOME|\$\{?HOME\}?|\$\{?CLAUDE_CONFIG_DIR[^/]*)[^\s`'\"]*/skills/[a-z0-9-]+/(bin|scripts)/"
)


def tracked(prefix: str) -> list[Path]:
    out = subprocess.run(
        ["git", "ls-files", "-z", prefix], cwd=ROOT, check=True, capture_output=True
    ).stdout
    return [ROOT / name for name in out.decode().split("\0") if name]


def shell_scripts() -> list[Path]:
    return [
        path
        for path in tracked("skills") + tracked("hooks") + tracked("scripts")
        if path.is_file() and (path.suffix == ".sh" or SHELL_SHEBANG.match(path.read_bytes()[:64]))
    ]


def bash4_findings(text: str) -> list[str]:
    found = []
    for number, line in enumerate(text.splitlines(), 1):
        code = line.split(" #", 1)[0]
        if code.lstrip().startswith("#"):
            continue
        found += [f"{number}: {name}" for name, rx in BASH4_FEATURES.items() if rx.search(code)]
    return found


def test_shell_scripts_exist() -> None:
    assert shell_scripts()


@pytest.mark.parametrize("script", shell_scripts(), ids=lambda p: str(p.relative_to(ROOT)))
def test_shell_script_runs_on_bash_32(script: Path) -> None:
    assert not bash4_findings(script.read_text(encoding="utf-8")), script
    bash = "/bin/bash" if Path("/bin/bash").exists() else shutil.which("bash")
    result = subprocess.run([bash, "-n", str(script)], capture_output=True, text=True)
    assert result.returncode == 0, result.stderr


@pytest.mark.parametrize(
    "snippet",
    [
        "declare -A seen",
        "local -A map=()",
        "mapfile -t lines < f",
        'echo "${name,,}"',
        'echo "${name^^}"',
        'echo "${value@Q}"',
        "coproc worker { cat; }",
        "make &>> log",
        "make |& tee log",
        "declare -n ref=x",
    ],
)
def test_bash4_check_catches(snippet: str) -> None:
    assert bash4_findings(snippet)


@pytest.mark.parametrize(
    "snippet", ['echo "${name}"', "a || b", "x=$((1 << 2))", "# mapfile in a comment"]
)
def test_bash4_check_passes_bash_32(snippet: str) -> None:
    assert not bash4_findings(snippet)


def personal_path_findings(text: str, home: str) -> list[str]:
    found = PERSONAL_PATH.findall(text)
    if home and home not in ("/", "/root") and home in text:
        found.append(home)
    return found


def test_skills_hold_no_personal_paths() -> None:
    home = str(Path.home())
    problems = {}
    for path in tracked("skills") + tracked(".agents"):
        if path.is_file() and path.name != "LICENSE":
            found = personal_path_findings(path.read_text(encoding="utf-8", errors="replace"), home)
            if found:
                problems[str(path.relative_to(ROOT))] = found
    assert not problems


@pytest.mark.parametrize(
    "text", ["see /Users/alice/Projects/x", "cd /home/bob/src", "/Users/me2/x"]
)
def test_personal_path_check_catches(text: str) -> None:
    assert personal_path_findings(text, "/nonexistent-home")


@pytest.mark.parametrize("text", ["/Users/<you>/.codex", "/home/u/s", "$HOME/.config"])
def test_personal_path_check_passes_placeholders(text: str) -> None:
    assert not personal_path_findings(text, "/nonexistent-home")


def test_skill_docs_call_scripts_through_the_skill_folder() -> None:
    problems = {}
    for path in tracked("skills"):
        if path.suffix == ".md":
            found = INSTALL_PATH_SCRIPT.findall(path.read_text(encoding="utf-8"))
            if found:
                problems[str(path.relative_to(ROOT))] = found
    assert not problems


@pytest.mark.parametrize(
    "text",
    [
        "run ~/.claude/skills/simq/bin/simq status",
        '"${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/simq/bin/simq"',
        "python3 ~/.agents/skills/orchestrate/scripts/orch.py",
    ],
)
def test_install_path_check_catches(text: str) -> None:
    assert INSTALL_PATH_SCRIPT.search(text)


@pytest.mark.parametrize(
    "text", ["`bin/simq` in the folder of this file", "still load `~/.agents/skills`, so"]
)
def test_install_path_check_passes(text: str) -> None:
    assert not INSTALL_PATH_SCRIPT.search(text)
