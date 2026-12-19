"""Reversible file updates for a validated, idle, isolated test profile."""
import base64
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import tempfile


SEED = "scripts/lib/ns_seed.luau"
TYPES = {"scripts": ".luau", "plugins": ".asi", "licenses": ".txt"}


def _digest(data):
    return hashlib.sha256(data).hexdigest() if data is not None else None


def _inspect(path, directory=False):
    """Reject links, Windows junctions and unexpected file types along the entire path."""
    path = path.absolute()
    if ".." in path.parts:
        raise ValueError(f"Unsafe path: {path}")
    for part in (*reversed(path.parents), path):
        try:
            info = part.lstat()
        except FileNotFoundError:
            return None
        folder = directory or part != path
        if (getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT
                or not (stat.S_ISDIR(info.st_mode) if folder else stat.S_ISREG(info.st_mode))
                or not folder and info.st_nlink != 1):
            raise ValueError(f"Expected a regular, unlinked path: {part}")
    return info


def validate_names(names):
    # Restrict components on every OS so a preview agrees with Windows behavior.
    seen = {}
    for name in names:
        parts = name.split("/") if isinstance(name, str) else []
        if (len(parts) < 2 or parts[0] not in TYPES or not name.endswith(TYPES[parts[0]])
                or any(not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.-]*", p) or p.endswith(".")
                       or re.fullmatch(r"(?i)(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])", p.split(".")[0])
                       for p in parts)):
            raise ValueError(f"Unsafe deployment name: {name}")
        for i in range(1, len(parts) + 1):
            key = "/".join(parts[:i])
            value = (key, i == len(parts))
            if seen.setdefault(key.lower(), value) != value:
                raise ValueError(f"Conflicting deployment names: {name}")


def _target(runner, name):
    path = runner / name
    info = _inspect(path)
    parent = runner
    for part in name.split("/"):
        if parent.exists() and any(p.name != part and p.name.lower() == part.lower()
                                   for p in parent.iterdir()):
            raise ValueError(f"Conflicting capitalization: {name}")
        parent /= part
    parked = (path.parent / ".disabled" / path.name, path.with_name(path.name + ".off"),
              path.with_name(path.name + ".disabled"))
    if any(_inspect(p) for p in parked):
        raise ValueError(f"Disabled file: {name}")
    return path, info


@contextmanager
def _locked(profile):
    """Serialize profile operations without creating files on preview or leaving stale locks."""
    marker = profile / "profile.json"
    if not _inspect(marker) or not _inspect(profile / "runner/vodka.exe"):
        raise ValueError("Expected an isolated profile and runner")
    with marker.open("rb") as f:
        try:
            if os.name == "nt":
                import msvcrt
                f.seek(0, os.SEEK_END)
                msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                import fcntl
                fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as exc:
            raise ValueError("Profile is busy") from exc
        yield


def _history(profile, *, recovery=False):
    folder = profile / "deployments"
    logs = []
    if _inspect(folder, directory=True):
        for path in sorted(folder.iterdir()):
            if path.name.startswith(".tmp-") and _inspect(path):
                continue  # Inert scratch files left by a hard interruption.
            if (not _inspect(path) or not re.fullmatch(r"[0-9]{8}-[0-9a-f]{64}\.(json|pending)", path.name)
                    or int(path.name[:8]) != len(logs) + 1 or logs and logs[-1].suffix == ".pending"):
                raise ValueError("Invalid deployment history")
            logs.append(path)
    if logs and logs[-1].suffix == ".pending" and not recovery:
        raise ValueError("Incomplete deployment or rollback. Run rollback first.")
    return logs


def check_pending(profile: Path):
    """Refuse to start a runner until an interrupted operation has been rolled back."""
    with _locked(profile):
        _history(profile)


def _read(log):
    raw = log.read_bytes()
    if _digest(raw) != log.stem[9:]:
        raise ValueError("Damaged deployment backup")
    data = json.loads(raw)
    validate_names(data["files"])
    parents = {p.as_posix() for key in data["files"] for p in Path(key).parents if p != Path(".")}
    if not set(data["created_dirs"]) <= parents:
        raise ValueError("Invalid directory in deployment backup")
    return data


def _expected(history):
    expected = {}
    for log in history:
        expected.update({k: v["after"] for k, v in _read(log)["files"].items()})
    validate_names(expected)
    return expected


def expected_changes(profile: Path) -> dict[str, str]:
    """Return file hashes from committed deployments, independent of the current runner."""
    with _locked(profile):
        return _expected(_history(profile))


def _write(folder, target, data, previous=None):
    # Keep both the write-ahead record and scratch files outside the runner.
    fd, filename = tempfile.mkstemp(dir=folder, prefix=".tmp-")
    tmp = Path(filename)
    try:
        with os.fdopen(fd, "wb") as out:
            out.write(data)
            out.flush()
            os.fsync(out.fileno())
        if previous:
            tmp.chmod(previous["mode"])
            os.utime(tmp, ns=(previous["atime"], previous["mtime"]))
        os.replace(tmp, target)
    finally:
        tmp.unlink(missing_ok=True)


def deploy(profile: Path, sources: dict[str, Path], *, apply: bool = False, hashes=None):
    """Preview or install a set of selected files. One rollback undoes one nonempty change."""
    if not sources:
        raise ValueError("No files selected for deployment")
    runner, folder = profile / "runner", profile / "deployments"
    report = dict(action="deploy", applied=False, create=[], replace=[], preserve=[], unchanged=[])
    with _locked(profile):
        history = _history(profile)
        expected = _expected(history)
        files, content, created_dirs = {}, {}, set()
        selected = expected.keys() | sources.keys()
        validate_names(selected)
        for name in sorted(selected):
            path, info = _target(runner, name)
            if info and name.lower() == SEED:
                if name in sources:
                    report["preserve"].append(name)
                continue
            old = path.read_bytes() if info else None
            if name in expected and _digest(old) != expected[name]:
                raise ValueError(f"Changed since deployment: {name}")
            if name not in sources:
                continue
            src = sources[name]
            if not _inspect(src) or src.resolve().is_relative_to(profile.resolve()):
                raise ValueError(f"Expected an external source: {name}")
            new = src.read_bytes()
            if hashes is not None and _digest(new) != hashes.get(name):
                raise ValueError(f"Staged file changed before deployment: {name}")
            if old == new:
                report["unchanged"].append(name)
                continue
            report["replace" if info else "create"].append(name)
            previous = dict(bytes=base64.b64encode(old).decode("ascii"), mode=stat.S_IMODE(info.st_mode),
                            atime=info.st_atime_ns, mtime=info.st_mtime_ns) if info else None
            files[name] = dict(before=previous, after=_digest(new))
            content[name] = new
            created_dirs.update(p.as_posix() for p in Path(name).parents if not (runner / p).exists())
        if not apply or not files:
            return report

        raw = json.dumps(dict(files=files, created_dirs=sorted(created_dirs))).encode()
        folder.mkdir(exist_ok=True)
        pending = folder / f"{len(history) + 1:08}-{_digest(raw)}.pending"
        _write(folder, pending, raw)
        try:
            for name, new in content.items():
                path, info = _target(runner, name)
                prior = files[name]["before"]
                if (path.read_bytes() if info else None) != _before(prior):
                    raise ValueError(f"Changed during deployment: {name}")
                path.parent.mkdir(parents=True, exist_ok=True)
                _write(folder, path, new)
            pending.rename(pending.with_suffix(".json"))
        except BaseException:
            if pending.exists():
                _restore(profile, pending, True)
            raise
        report["applied"] = True
        return report


def _before(previous):
    return base64.b64decode(previous["bytes"], validate=True) if previous else None


def _restore(profile, log, apply):
    data = _read(log)
    runner = profile / "runner"
    recovering = log.suffix == ".pending"
    report = dict(action="rollback", applied=apply, recovering=recovering, remove=[], restore=[])
    # A pending transaction can already be partially restored. Refuse all third versions.
    for name, entry in data["files"].items():
        path, info = _target(runner, name)
        current = path.read_bytes() if info else None
        if recovering and current == _before(entry["before"]):
            continue
        if _digest(current) != entry["after"]:
            raise ValueError(f"Changed since deployment: {name}")
        report["restore" if entry["before"] else "remove"].append(name)
    if apply:
        if not recovering:
            log = log.rename(log.with_suffix(".pending"))
        for name in report["restore"] + report["remove"]:
            path, info = _target(runner, name)
            entry = data["files"][name]
            if not info or _digest(path.read_bytes()) != entry["after"]:
                raise ValueError(f"Changed during rollback: {name}")
            if previous := entry["before"]:
                _write(log.parent, path, _before(previous), previous)
            else:
                path.unlink()
        for name in reversed(data["created_dirs"]):
            path = runner / name
            if _inspect(path, directory=True) and not any(path.iterdir()):
                path.rmdir()
        log.unlink()
    return report


def rollback(profile: Path, *, apply: bool = False):
    """Preview or undo the latest deployment, including a partially completed transaction."""
    with _locked(profile):
        history = _history(profile, recovery=True)
        if not history:
            raise ValueError("No deployment to roll back")
        return _restore(profile, history[-1], apply)
