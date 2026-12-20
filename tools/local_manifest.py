"""Resolve project inputs to a portable, exact runtime inventory before testing."""
import json
from pathlib import Path
import re
import runpy
import subprocess

from check_tree import local_artifact
import gtamods as gm
from local_deploy import RESERVED, validate_names
from local_profiles import child, load, plain, tree

SCHEMA = "gtamods.project.v2"
TARGET = {"game": "1.0.2.1", "vodka": "0.8.1", "vise": gm.VISE_VERSION}
LICENSES = {"licenses/VISE.txt", "licenses/Luau.txt"}
ENTRIES = "scripts/*.luau"
LAB_COORDS = "scripts/lib/ns_garage.luau"


def template(name, kind, author="GtaMods contributors", version="0.1.0"):
    files = [ENTRIES] if kind != "cpp" else []
    if kind != "luau":
        files.append(f"plugins/{name}.asi")
    return {"schema": SCHEMA, "name": name, "kind": kind, "version": version,
            "author": author, "compatibility": TARGET.copy(),
            "dependencies": {"shared": [], "vise": []}, "files": files}


def _strings(items):
    return (isinstance(items, list) and all(isinstance(s, str) and s for s in items)
            and len(set(items)) == len(items))


def validate(data, name):
    gm.require(isinstance(data, dict) and set(data) == set(template(name, "luau"))
               and data["schema"] == SCHEMA and data["name"] == name
               and data["kind"] in ("luau", "cpp", "hybrid"), f"Invalid project manifest for {name}")
    author = data["author"]
    gm.require(isinstance(author, str) and author.strip() and author.isprintable()
               and isinstance(data["version"], str) and re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", data["version"]),
               "Specify an author and a three-part numeric version")
    gm.require(data["compatibility"] == TARGET, f"Unsupported compatibility target. Expected {TARGET}")
    deps = data["dependencies"]
    gm.require(isinstance(deps, dict) and set(deps) == {"shared", "vise"}, "Invalid dependency groups")
    for group, pattern in (("shared", r"gm_[a-z0-9_]+"), ("vise", r"[a-z][a-z0-9_]*")):
        values = deps[group]
        gm.require(_strings(values) and all(re.fullmatch(pattern, item) and item != "vise_test"
                                           for item in values), f"Invalid or duplicate {group} dependency")
    gm.require(not set(deps["shared"]).intersection(deps["vise"]), "Conflicting dependencies")
    gm.require(_strings(data["files"]) and data["files"], "Expected a nonempty list of distinct files")
    if data["kind"] == "cpp":
        gm.require(not any(deps.values()) and data["files"] == [f"plugins/{name}.asi"],
                   "A C++ project contains only its named plugin")
    validate_names(f for f in data["files"] if f != ENTRIES)


def shared_names(mod):
    path = mod / "shared.txt"
    if not path.exists():
        return []
    lines = plain(path).read_text(encoding="utf-8-sig").splitlines()
    names = [s for line in lines if (s := line.strip()) and not s.startswith("#")]
    gm.require(_strings(names) and all(re.fullmatch(r"gm_[a-z0-9_]+", s) for s in names),
               "Invalid or duplicate shared module name")
    return names


def check_runtime(project, name, declared):
    """Apply the same path rules to sources, saved stages and package members."""
    validate_names([name])
    parts = name.split("/")
    owner = RESERVED.get(name.lower())
    gm.require(not owner or owner == project, f"{name} is reserved for {owner}")
    gm.require(not local_artifact(name) and not name.lower().endswith(".test.luau")
               and parts[-1].lower() != "vise_test.luau"
               and not {"tests", "build", "out", "bin", "obj", "__pycache__"}.intersection(
                   p.lower() for p in parts[:-1]), f"Private or test file: {name}")
    if name.startswith("scripts/assets/"):
        gm.require(declared and parts[2] == project.split("/")[-1], f"Undeclared or misplaced asset: {name}")
    else:
        gm.require(parts[0] == "scripts" and name.endswith(".luau")
                   and (len(parts) == 2 or len(parts) == 3 and parts[1] == "lib"),
                   f"Unexpected script file: {name}")


def _asset(path):
    if path.suffix == ".json":
        json.loads(path.read_text(encoding="utf-8-sig"))
    else:
        with path.open("rb") as stream:
            header = stream.read(12)
        gm.require(path.suffix == ".png" and header.startswith(b"\x89PNG\r\n\x1a\n")
                   or path.suffix == ".wav" and header[:4] == b"RIFF" and header[8:] == b"WAVE"
                   or path.suffix == ".ttf" and header[:4] in (b"\x00\x01\x00\x00", b"true"),
                   f"Invalid asset header: {path.name}")


def _check_ignored(paths):
    if not paths or not (gm.ROOT / ".git").exists():
        return
    names = [p.relative_to(gm.ROOT).as_posix() for p in paths]
    check = subprocess.run(["git", "check-ignore", "--no-index", "-z", "--stdin"], cwd=gm.ROOT,
                           input=("\0".join(names) + "\0").encode(), capture_output=True)
    gm.require(check.returncode in (0, 1), "Could not check Git exclusions")
    if check.stdout:
        raise ValueError(f"Ignored mod input: {check.stdout.split(bytes(1))[0].decode('utf-8', 'replace')}")


def dependency_files(deps):
    names = {f"scripts/lib/{item}.luau" for items in deps.values() for item in items}
    return names | LICENSES if deps["vise"] else names


def _imports(code, masked, modules, label):
    """Only direct literal imports can be matched against the packaged library set."""
    for token in re.finditer(r"\brequire\b", masked):
        prefix = masked[:token.start()]
        protected = re.search(r"\bpcall\s*\(\s*$", prefix)
        operator = r"\s*,\s*" if protected else r"\s*\(?\s*"
        match = re.match(operator + r"""(["'])([A-Za-z0-9_.-]+)\1""", code[token.end():])
        gm.require(match, f"Use a direct require with a literal module name in {label}")
        name = match[2]
        gm.require(name != "vise_test" and name in modules,
                   f"Missing runtime library {name} in {label}. Declare it in gtamods.json.")


def check_imports(scripts, validator):
    modules = {path.stem for path in (scripts / "lib").glob("*.luau")}
    helpers = None
    for path in scripts.rglob("*.luau"):
        source = path.read_text(encoding="utf-8-sig")
        if "require" not in source:
            continue
        # Reuse the pinned validator's syntax handling, including long comments.
        if helpers is None:
            helpers = runpy.run_path(str(validator))
        code, _ = helpers["strip_luau_comments"](source)
        _imports(code, helpers["mask_luau_strings"](code), modules, path.name)


def nightshift():
    """Keep the dedicated native stage and its portable subset in agreement."""
    from check_tree import default_seed
    from local_package import NIGHTSHIFT_FILES, SEED
    data = load(plain(gm.LAB / "gtamods.json"))
    validate(data, gm.LAB.name)
    scripts = {p.relative_to(gm.LAB).as_posix() for p in tree(gm.LAB / "scripts")}
    gm.require(data["kind"] == "hybrid" and scripts == {p for p in data["files"] if p.startswith("scripts/")}
               and set(data["files"]) | dependency_files(data["dependencies"]) == NIGHTSHIFT_FILES,
               "Unexpected Nightshift source or dependency")
    gm.require(default_seed((gm.LAB / SEED).read_bytes()), "Use the stock Nightshift seed")
    data["files"] = sorted(NIGHTSHIFT_FILES)
    return data


def resolve(mod, kind):
    """Expand only the entry wildcard and legacy shared.txt. Never infer assets."""
    name, project = mod.name, gm.project_id(mod)
    marker = mod / "gtamods.json"
    data = load(plain(marker)) if marker.exists() else {}
    own = {p.relative_to(mod).as_posix(): p for p in tree(mod / "scripts")} if (mod / "scripts").exists() else {}
    # LabDebug explicitly lists the live lab geometry. Keep one source so the
    # two packages always agree on the file they install at the same path.
    if mod == gm.ROOT / "mods/LabDebug" and LAB_COORDS in data.get("files", []):
        gm.require(LAB_COORDS not in own, "LabDebug cannot shadow the Nightshift coordinates")
        own[LAB_COORDS] = plain(child(gm.LAB, LAB_COORDS))
    if data.get("schema") != SCHEMA:  # Markerless Luau and v1 native projects.
        data = template(name, kind)
        data["files"].extend(f for f in own if f.startswith("scripts/lib/"))
    data["dependencies"]["shared"].extend(shared_names(mod))
    validate(data, name)
    gm.require(data["kind"] == kind, "Project kind changed during build")
    files = set(data["files"])
    if ENTRIES in files:
        files.remove(ENTRIES)
        entries = {f for f in own if f.count("/") == 1 and f.endswith(".luau")}
        gm.require(not files.intersection(entries), "List individual entries or use scripts/*.luau")
        files.update(entries)
    for rel, path in own.items():
        check_runtime(project, rel, rel in files)
        if rel.startswith("scripts/assets/"):
            _asset(path)
    plugin = {f"plugins/{name}.asi"} if kind != "luau" else set()
    gm.require(files == set(own) | plugin and (kind != "cpp" or not own),
               f"Undeclared or missing project files: {sorted(files ^ (set(own) | plugin))}")
    deps = data["dependencies"]
    added = dependency_files(deps)
    gm.require(not files.intersection(added), "A local file shadows a dependency")
    _check_ignored([*own.values(), *(gm.ROOT / "shared/luau" / (s + ".luau") for s in deps["shared"])])
    data["files"] = sorted(files | added)
    validate(data, name)
    return data


def stage(home, mod, dest, data):
    deps = data["dependencies"]
    for rel in data["files"]:
        if rel.startswith("plugins/"):
            continue
        if rel in LICENSES or rel.startswith("scripts/lib/") and Path(rel).stem in deps["vise"]:
            source = child(home / "vendor" / gm.BUNDLE, rel)
        elif rel.startswith("scripts/lib/") and Path(rel).stem in deps["shared"]:
            source = child(gm.ROOT, "shared", "luau", Path(rel).name)
        elif mod == gm.ROOT / "mods/LabDebug" and rel == LAB_COORDS:
            source = child(gm.LAB, rel)
        else:
            source = child(mod, rel)
        gm.require(source.is_file(), f"Missing declared input: {rel}")
        target = dest / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        with target.open("xb") as out:
            out.write(plain(source).read_bytes())
