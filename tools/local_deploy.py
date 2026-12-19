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
ASSETS = (".json", ".png", ".wav", ".ttf")
RESERVED = {
    "scripts/gtamodsdevtools.luau": "DevTools",
    "scripts/interaction.luau": "examples/Interaction",
    "scripts/nightshiftlab.luau": "NightshiftLab",
    SEED: "NightshiftLab",
    "plugins/nightshiftpocket.asi": "NightshiftLab",
}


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


def validate_names(names, *, legacy=False):
    # Restrict components on every OS so a preview agrees with Windows behavior.
    seen = {}
    for name in names:
        parts = name.split("/") if isinstance(name, str) else []
        asset = len(parts) >= 2 and parts[0] == "scripts" and parts[1].lower() == "assets"
        # Older file-only journals permitted Luau under any scripts/ subdirectory.
        if legacy and asset and name.endswith(".luau"):
            asset = False
        if (len(parts) < 2 or parts[0] not in TYPES
                or (asset and (len(parts) < 4 or parts[1] != "assets" or not name.endswith(ASSETS)))
                or (not asset and not name.endswith(TYPES[parts[0]]))
                or any(not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.-]*", p) or p.endswith(".")
                       or re.fullmatch(r"(?i)(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])", p.split(".")[0])
                       for p in parts)):
            raise ValueError(f"Unsafe deployment name: {name}")
        for i in range(1, len(parts) + 1):
            key = "/".join(parts[:i])
            value = (key, i == len(parts))
            if seen.setdefault(key.lower(), value) != value:
                raise ValueError(f"Conflicting deployment names: {name}")


def _inventory(owners):
    """Validate the complete set of projects, including consumers reusing unchanged files."""
    if not isinstance(owners, dict) or not owners:
        raise ValueError("Missing deployment ownership")
    seen, claims, files = set(), {}, {}
    for project, inventory in owners.items():
        if (not isinstance(project, str) or not re.fullmatch(r"(?:examples/)?[A-Za-z][A-Za-z0-9_-]{0,63}", project)
                or project.lower() in seen or not isinstance(inventory, dict) or not inventory):
            raise ValueError(f"Invalid or duplicate deployment project: {project}")
        seen.add(project.lower())
        leaf = project.split("/")[-1]
        validate_names(inventory)
        for name, digest in inventory.items():
            if not isinstance(digest, str) or not re.fullmatch(r"[a-f0-9]{64}", digest):
                raise ValueError(f"Invalid deployment hash: {project} / {name}")
            reserved = RESERVED.get(name.lower())
            if reserved and reserved != project:
                raise ValueError(f"{name} is reserved for {reserved}")
            if name.startswith("plugins/"):
                plugin = "NightshiftPocket" if project == "NightshiftLab" else leaf
                if name != f"plugins/{plugin}.asi" or plugin.lower() == "vise-luau":
                    raise ValueError(f"Unexpected plugin for {project}: {name}")
            if name.startswith("scripts/assets/") and name.split("/")[2] != leaf:
                raise ValueError(f"Unexpected asset for {project}: {name}")
            if name in files and (not name.startswith("scripts/lib/") or files[name] != digest):
                raise ValueError(f"Conflicting owners for {name}: {', '.join([*claims[name], project])}. "
                                 "Retest and deploy all owners together with identical shared libraries.")
            claims.setdefault(name, []).append(project)
            files[name] = digest
    validate_names(files)
    return files


def _check_manifests(manifests, owners):
    """Keep resolved build metadata tied to the projects in this transaction."""
    if not isinstance(manifests, dict) or not manifests.keys() <= owners.keys():
        raise ValueError("Unexpected deployment manifests")
    for project, manifest in manifests.items():
        if (not isinstance(manifest, dict) or manifest.get("schema") != "gtamods.project.v2"
                or manifest.get("name") not in (project, project.split("/")[-1])
                or not isinstance(manifest.get("version"), str) or not isinstance(manifest.get("dependencies"), dict)):
            raise ValueError(f"Invalid deployment manifest for {project}")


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
    logs, held = [], set()
    if _inspect(folder, directory=True):
        for path in sorted(folder.iterdir()):
            if path.name.startswith(".tmp-") and _inspect(path):
                continue  # Inert scratch files left by a hard interruption.
            if path.name.startswith(".held-") and _inspect(path):
                held.add(path)
                continue
            if (not _inspect(path) or not re.fullmatch(r"[0-9]{8}-[0-9a-f]{64}\.(json|pending)", path.name)
                    or int(path.name[:8]) != len(logs) + 1 or logs and logs[-1].suffix == ".pending"):
                raise ValueError("Invalid deployment history")
            logs.append(path)
    if held and (not logs or logs[-1].suffix != ".pending" or
                 not held <= {_held(folder, name) for name in _read(logs[-1])["files"]}):
        raise ValueError("Unexpected displaced file in deployment history")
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
    if (not isinstance(data, dict) or not isinstance(data.get("files"), dict)
            or not isinstance(data.get("created_dirs"), list)
            or not all(isinstance(p, str) for p in data["created_dirs"])):
        raise ValueError("Invalid deployment backup")
    if "owners" in data:
        projects = data.get("projects")
        if (not isinstance(data["owners"], dict) or not isinstance(projects, list) or not projects
                or not all(isinstance(p, str) and p in data["owners"] for p in projects)):
            raise ValueError("Invalid deployment ownership")
        _check_manifests(data.get("manifests", {}), data["owners"])
    elif not data["files"]:
        raise ValueError("Empty legacy deployment backup")
    validate_names(data["files"], legacy="owners" not in data)
    for entry in data["files"].values():
        if (not isinstance(entry, dict) or "before" not in entry or not isinstance(entry.get("after"), str)
                or not re.fullmatch(r"[a-f0-9]{64}", entry["after"])):
            raise ValueError("Invalid deployment file record")
        old = entry["before"]
        if old is not None:
            if (not isinstance(old, dict) or not isinstance(old.get("bytes"), str)
                    or not all(type(old.get(k)) is int for k in ("mode", "atime", "mtime"))):
                raise ValueError("Invalid deployment file backup")
            _before(old)  # Reject corrupt base64 before planning any writes.
    parents = {p.as_posix() for key in data["files"] for p in Path(key).parents if p != Path(".")}
    if not set(data["created_dirs"]) <= parents:
        raise ValueError("Invalid directory in deployment backup")
    return data


def _state(history):
    expected, owners, manifests = {}, {}, {}
    for log in history:
        record = _read(log)
        expected.update({k: v["after"] for k, v in record["files"].items()})
        # A legacy journal is sufficient for undo but cannot identify library consumers.
        if "owners" in record:
            owners = record["owners"]
            manifests = record.get("manifests", {})
            if _inventory(owners) != expected:
                raise ValueError("Deployment ownership does not match the journal")
        elif owners:
            raise ValueError("Missing ownership in deployment history")
    validate_names(expected, legacy=not owners)
    return expected, owners, manifests


def expected_changes(profile: Path) -> dict[str, str]:
    """Return file hashes from committed deployments, independent of the current runner."""
    with _locked(profile):
        return _state(_history(profile))[0]


def ownership_status(profile: Path) -> str:
    """Distinguish verified historical bytes from a deployment with known consumers."""
    with _locked(profile):
        history = _history(profile)
        if not history:
            return "baseline"
        return "recorded" if "owners" in _read(history[-1]) else "legacy"


def _verify(runner, expected):
    for name, digest in expected.items():
        path, info = _target(runner, name)
        if not info or _digest(path.read_bytes()) != digest:
            raise ValueError(f"Changed since deployment: {name}")


def deployed_projects(profile: Path) -> dict[str, dict[str, str]]:
    """Verified active project inventories. Legacy entries confer no project identity."""
    with _locked(profile):
        expected, owners, _ = _state(_history(profile))
        _verify(profile / "runner", expected)
        return owners


def deployed_plugins(profile: Path) -> dict[str, str]:
    """Only plugin paths attributed to a verified deployment, never the VISE loader."""
    return {name: digest for files in deployed_projects(profile).values()
            for name, digest in files.items() if name.startswith("plugins/")}


def _move_new(source, target):
    """Atomic rename without clobbering a new file at the destination."""
    try:
        if os.name == "nt":
            source.rename(target)  # On Windows rename fails when the destination exists.
        else:
            # POSIX rename would silently replace the destination. Linux tests use
            # renameat2 with RENAME_NOREPLACE. Fail closed on unsupported systems.
            import ctypes
            libc = ctypes.CDLL(None, use_errno=True)
            if not hasattr(libc, "renameat2"):
                raise OSError("Deployment requires atomic no-replace rename support")
            if libc.renameat2(-100, os.fsencode(source), -100, os.fsencode(target), 1):
                error = ctypes.get_errno()
                raise OSError(error, os.strerror(error), target)
    except FileExistsError as exc:
        raise ValueError(f"Changed during deployment or rollback: {target}") from exc


def _held(folder, name):
    return folder / (".held-" + _digest(name.encode()))


def _check_held(held, *expected):
    if not _inspect(held) or _digest(held.read_bytes()) not in expected:
        raise ValueError(f"Changed during deployment or rollback. Preserve and inspect {held}")


def _exchange(folder, target, tmp, expected):
    # Take custody of the actual file, then check those bytes. A concurrent editor
    # can still create a new destination. Publishing must never replace it.
    runner = folder.parent / "runner"
    name = target.relative_to(runner).as_posix()
    _, info = _target(runner, name)
    if bool(info) != (expected is not None):
        raise ValueError(f"Changed during deployment or rollback: {name}")
    if expected is None:
        _move_new(tmp, target)
        return
    held = _held(folder, name)
    _move_new(target, held)
    try:
        _check_held(held, expected)
        if tmp is not None:
            _move_new(tmp, target)
        elif target.exists():
            raise ValueError(f"Changed during rollback: {name}")
        _check_held(held, expected)
        held.unlink()
    except BaseException as exc:
        if not target.exists() and held.exists():
            _move_new(held, target)
            if isinstance(exc, ValueError):
                raise ValueError(f"Changed during deployment or rollback: {name}") from exc
        raise


def _write(folder, target, data, previous=None, expected=None):
    # Keep both the write-ahead record and scratch files outside the runner.
    if data is None:
        _exchange(folder, target, None, expected)
        return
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
        if target.parent == folder:
            _move_new(tmp, target)
        else:
            _exchange(folder, target, tmp, expected)
    finally:
        tmp.unlink(missing_ok=True)


def _project_plan(sources, hashes, expected, active, adopt_legacy):
    """Merge a batch of full tested project inventories with the committed owners."""
    incoming = getattr(sources, "owners", None)
    if incoming is None:
        if active or adopt_legacy:
            raise ValueError("Supply tested project ownership for this profile")
        return {}, hashes  # Compatibility with the original file-only API.
    declared = _inventory(incoming)
    if declared.keys() != sources.keys() or (hashes is not None and declared != hashes):
        raise ValueError("Deployment ownership does not match the selected tested files")
    if adopt_legacy:
        if active or not expected or declared != expected:
            raise ValueError("To adopt a legacy journal, resubmit every installed project at its exact tested version")
    elif expected and not active:
        raise ValueError("Legacy deployment ownership unknown. Roll back or resubmit all matching tested "
                         "projects with --adopt-legacy before updating.")
    for project, files in incoming.items():
        obsolete = active.get(project, {}).keys() - files.keys()
        if obsolete:
            raise ValueError(f"Obsolete files for {project}: {', '.join(sorted(obsolete))}. "
                             "Roll back the previous deployment before installing a renamed or reduced stage.")
    owners = active | {project: files.copy() for project, files in incoming.items()}
    _inventory(owners)
    return owners, declared


def _source(profile, src, name, hashes):
    if not _inspect(src) or src.resolve().is_relative_to(profile.resolve()):
        raise ValueError(f"Expected an external source: {name}")
    new = src.read_bytes()
    if hashes is not None and _digest(new) != hashes.get(name):
        raise ValueError(f"Staged file changed before deployment: {name}")
    return new


def deploy(profile: Path, sources: dict[str, Path], *, apply: bool = False, hashes=None, adopt_legacy=False):
    """Preview or install a set of selected files. One rollback undoes one nonempty change."""
    if not sources:
        raise ValueError("No files selected for deployment")
    runner, folder = profile / "runner", profile / "deployments"
    report = dict(action="deploy", applied=False, create=[], replace=[], preserve=[], unchanged=[])
    with _locked(profile):
        history = _history(profile)
        expected, active, previous_manifests = _state(history)
        owners, hashes = _project_plan(sources, hashes, expected, active, adopt_legacy)
        files, content, created_dirs = {}, {}, set()
        selected = expected.keys() | sources.keys()
        validate_names(selected)
        for name in sorted(selected):
            path, info = _target(runner, name)
            new = _source(profile, sources[name], name, hashes) if name in sources else None
            if info and name.lower() == SEED:
                if name in sources:
                    report["preserve"].append(name)
                    if owners:
                        if adopt_legacy and _digest(path.read_bytes()) != expected[name]:
                            raise ValueError(f"Changed since deployment: {name}")
                        if name in expected:
                            owners["NightshiftLab"][name] = expected[name]
                        else:
                            del owners["NightshiftLab"][name]  # Never claim private inventory.
                continue
            old = path.read_bytes() if info else None
            if name in expected and _digest(old) != expected[name]:
                raise ValueError(f"Changed since deployment: {name}")
            if name not in sources:
                continue
            if owners and info and name not in expected:
                raise ValueError(f"Cannot replace an unmanaged file: {name}")
            if old == new:
                report["unchanged"].append(name)
                continue
            if not owners and name in expected and name.lower().startswith("scripts/lib/"):
                raise ValueError(f"Unknown legacy owners for {name}. Roll back or adopt all tested projects.")
            report["replace" if info else "create"].append(name)
            previous = dict(bytes=base64.b64encode(old).decode("ascii"), mode=stat.S_IMODE(info.st_mode),
                            atime=info.st_atime_ns, mtime=info.st_mtime_ns) if info else None
            files[name] = dict(before=previous, after=_digest(new))
            content[name] = new
            created_dirs.update(p.as_posix() for p in Path(name).parents if not (runner / p).exists())
        record = dict(files=files, created_dirs=sorted(created_dirs))
        manifests = {}
        if owners:
            owned_files = _inventory(owners)
            if owned_files != expected | {k: v["after"] for k, v in files.items()}:
                raise ValueError("Deployment ownership does not cover the planned files")
            supplied = getattr(sources, "manifests", {})
            _check_manifests(supplied, sources.owners)
            # Never attribute an old manifest to different bytes.
            manifests = {p: m for p, m in previous_manifests.items() if active[p] == owners[p]} | supplied
            report.update(projects=sorted(sources.owners), adopt_legacy=adopt_legacy,
                          ownership_changed=owners != active, manifests_changed=manifests != previous_manifests,
                          versions={p: m["version"] for p, m in supplied.items()})
            record.update(owners=owners, projects=report["projects"], manifests=manifests)
        if not apply or (not files and owners == active and manifests == previous_manifests):
            return report

        raw = json.dumps(record).encode()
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
                _write(folder, path, new, None, _digest(_before(prior)))
            if owners:
                _verify(runner, {k: v for k, v in owned_files.items()
                                 if k != SEED or k in files or adopt_legacy})
            _move_new(pending, pending.with_suffix(".json"))
        except ValueError:
            # A concurrent save could have produced the proposed bytes itself.
            # Never auto-undo a conflict. Leave the journal for reviewed recovery.
            raise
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
    if "owners" in data:
        report["projects"] = data["projects"]
        _verify(runner, {k: v for k, v in _inventory(data["owners"]).items()
                         if k not in data["files"] and k != SEED})
    displaced = []
    # A pending transaction can already be partially restored. Refuse all third versions.
    for name, entry in data["files"].items():
        path, info = _target(runner, name)
        current = path.read_bytes() if info else None
        held = _held(log.parent, name)
        if recovering and _inspect(held):
            # A hard interruption can leave either side of the exchange in custody.
            # If no new file was published, first put the displaced version back.
            _check_held(held, entry["after"], _digest(_before(entry["before"])))
            displaced.append((held, path, current, entry))
            if not info:
                current = held.read_bytes()
        if recovering and current == _before(entry["before"]):
            continue
        if _digest(current) != entry["after"]:
            raise ValueError(f"Changed since deployment: {name}")
        report["restore" if entry["before"] else "remove"].append(name)
    if apply:
        if not recovering:
            pending = log.with_suffix(".pending")
            _move_new(log, pending)
            log = pending
        for held, path, current, entry in displaced:
            _check_held(held, entry["after"], _digest(_before(entry["before"])))
            if current is None:
                _move_new(held, path)
            elif path.read_bytes() == current:
                held.unlink()
            else:
                raise ValueError(f"Changed during rollback: {path}")
        for name in report["restore"] + report["remove"]:
            path, info = _target(runner, name)
            entry = data["files"][name]
            if not info or _digest(path.read_bytes()) != entry["after"]:
                raise ValueError(f"Changed during rollback: {name}")
            previous = entry["before"]
            _write(log.parent, path, _before(previous), previous, entry["after"])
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
        _state(history)  # Validate the ownership chain before modifying live files.
        return _restore(profile, history[-1], apply)
