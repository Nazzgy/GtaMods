"""Check Git-visible files from the GtaMods checkout root, offline."""
import argparse
import hashlib
from pathlib import Path, PurePosixPath
import posixpath
import re
import subprocess
import sys
from urllib.parse import unquote


SEED = "mods/NightshiftLab/scripts/lib/ns_seed.luau"
LICENSE = "mods/NightshiftLab/native/KEROSENE-LICENSE.txt"
DEFAULT_SEED_SHA256 = "0420de7685b38b7aefbea46c896236627a4b8a172bcd2d87c4f9d55d165e0019"
EXTENSIONS = set("""
    .dll .pdb .obj .lib .asi .exe .disabled .zip .7z .rar .log .sav .dmp .etl .pix3
    .rpf .xvd .dxil .dgtex .ttpf .zdr .ztd .zft .ztyp .zmap
""".split())
LOCAL_DIRS = {
    ".data", "saves", "screenshots", "shader-replace", "stage", "logs", "graphify-out",
    "private", "runs", "profiles",
}
LOCAL_ROOTS = {"downloads", "vendor", "build", "out", "sdk"}
LOCAL_FILES = {
    "profile.json", "launcher-config.json", "vise.ini", "vise-bundle.json", "tested.json",
    "session.json", "result.json", "report.json", "settings.ini", "bindings.ini", "title-input.txt",
}
TEXT_FILES = set("""
    .md .rst .txt .html .py .luau .lua .cpp .hpp .c .h .cmake .in .ps1 .bat .cmd .sh
    .json .yaml .yml .toml .ini .cfg .xml .gitignore .gitattributes .gitmodules .editorconfig
""".split())
MACHINE_PATH = re.compile(
    r"\b(?:[a-z]|file):[/\\]|"
    r"(?<![\w:./\\])(?:[/\\](?:home|users)[/\\]|(?:\\{2,4}|//)[\w.-]+[/\\]+)[\w$.-]",
    re.IGNORECASE,
)


def default_seed(data: bytes) -> bool:
    return hashlib.sha256(data.replace(b"\r\n", b"\n")).hexdigest() == DEFAULT_SEED_SHA256


def local_artifact(name: str) -> bool:
    """Identify local output in either a checkout or a runtime-relative path."""
    path = PurePosixPath(name.replace("\\", "/").casefold())
    parts = path.parts
    return (path.suffix in EXTENSIONS or path.name in LOCAL_FILES
            or parts[0] in LOCAL_ROOTS or not LOCAL_DIRS.isdisjoint(parts[:-1])
            or path.match(".vise-*-manifest.json") or path.match("*.local.*")
            or path.match("frame-*.png") or path.match("*.log.[0-9]*")
            or any(part == "data" and parts[i + 2] == "storage" for i, part in enumerate(parts[:-2]))
            or (path.name == "ns_seed.luau" and name != SEED)
            or any(part.startswith(("vise-offline-luau-", "vise-runner-bundle-"))
                   or part.endswith(("-stage", ".local")) for part in parts[:-1]))


def git(*args):
    return subprocess.run(["git", *args], capture_output=True, check=True).stdout


def git_names(*args):
    return set(git(*args, "-z").decode("utf-8", "surrogateescape").split("\0")) - {""}


def read(name):
    # Windows may expose the checkout via an 8.3 alias (e.g. RUNNER~1).
    root = Path.cwd().resolve()
    path = root / name
    if not path.is_relative_to(root) or path.resolve() != path or not path.is_file():
        raise ValueError("Expected a regular checkout file")
    return path.read_bytes()


def broken_links(name, visible):
    """Check simple inline relative links, ignoring code examples, URLs and anchors."""
    fence = None
    for number, line in enumerate(read(name).decode("utf-8-sig").splitlines(), 1):
        prefix = line.lstrip()[:3]
        if prefix in ("```", "~~~"):
            if fence is None or fence == prefix:
                fence = prefix if fence is None else None
            continue
        if fence or line.startswith("    "):
            continue
        line = re.sub(r"`[^`]*`", "", line)
        for target in re.findall(r"\[[^\]]*\]\(([^()\s]+)\)", line):
            target = re.split("[?#]", target, maxsplit=1)[0]
            if not target or target.startswith("/") or ":" in target:
                continue
            relative = posixpath.normpath(posixpath.join(posixpath.dirname(name), unquote(target)))
            if relative not in visible:
                yield f"unresolved local link on line {number}"


def path_issues(name, location):
    try:
        data = read(name) if location == "checkout" else git("cat-file", "blob", ":" + name)
        for number, line in enumerate(data.decode("utf-8-sig").splitlines(), 1):
            local = re.sub(r"\b(?:https?|ftp)://[^\s)<>]+", " ", line, flags=re.IGNORECASE)
            if MACHINE_PATH.search(unquote(local)):
                yield name, f"machine-specific path in {location} on line {number}"
    except (OSError, ValueError):
        yield name, f"unreadable {location} text"


def issues(names):
    for name in (SEED, LICENSE):
        # A clean working file can hide a personalized seed staged in the index.
        try:
            indexed = git("cat-file", "blob", ":" + name)
            current = read(name)
        except (OSError, ValueError, subprocess.CalledProcessError):
            yield name, "required file missing, untracked or unreadable"
            continue
        if name == SEED and not all(map(default_seed, (indexed, current))):
            yield name, "restore the stock seed in the index and checkout"
        if name == LICENSE and not (indexed.strip() and current.strip()):
            yield name, "empty license"

    # Check the index separately when a subsequent edit or deletion hides a staged change.
    hidden = git_names("diff", "--cached", "--name-only", "--no-renames", "--diff-filter=AMT")
    if hidden:
        hidden &= git_names("ls-files", "--modified")
    visible = {name for name in names if Path(name).is_file()}
    visible.update(str(parent) for name in tuple(visible) for parent in PurePosixPath(name).parents)
    for name in sorted(names):
        path = PurePosixPath(name.casefold())
        parts = path.parts
        if local_artifact(name):
            yield name, "keep generated or private files outside Git"
            continue
        if ((len(parts) == 2 and parts[1] == "gtamods.json") or
            (len(parts) == 3 and parts[1] == "scripts" and parts[2].endswith(".luau")) or
            (len(parts) == 3 and parts[1:] == ("native", "cmakelists.txt"))):
            yield name, "put mod projects under mods/<name>/"
        elif name.lower().endswith(".md") and name in visible:
            try:
                for problem in broken_links(name, visible):
                    yield name, problem
            except (OSError, ValueError):
                yield name, "unreadable Markdown"
        if parts[0] == "legacy" or (path.suffix or path.name) not in TEXT_FILES:
            continue
        if name in visible:
            yield from path_issues(name, "checkout")
        if name in hidden:
            yield from path_issues(name, "index")


def main():
    argparse.ArgumentParser(description=__doc__).parse_args()
    try:
        if git("rev-parse", "--show-prefix").strip():
            print("Run from the checkout root.", file=sys.stderr)
            return 2
        names = git_names("ls-files", "--cached", "--others", "--exclude-standard")
        problems = list(issues(names))
    except subprocess.CalledProcessError as exc:
        print("Git could not inspect the checkout.", file=sys.stderr)
        return exc.returncode
    except (OSError, RuntimeError):
        print("Unable to read the checkout. Check Git and file access.", file=sys.stderr)
        return 2
    for name, message in problems:
        print(f"{name!a} | {message}", file=sys.stderr)
    print(f"Tree check | {len(names)} paths | {len(problems)} issues")
    return int(bool(problems))


if __name__ == "__main__":
    sys.exit(main())
