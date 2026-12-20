"""Create Luau projects and portable add-ons from successful local test runs."""
import hashlib
from io import BytesIO
from pathlib import Path
import re
import zipfile

import foundation_cli
import gtamods as gm
import local_manifest
from check_tree import default_seed, local_artifact
from local_deploy import SEED, validate_names
from local_profiles import child, plain, save


NIGHTSHIFT_SCRIPTS = {
    "scripts/NightshiftLab.luau",
    "scripts/lib/vise_helpers.luau", "scripts/lib/world_nav.luau", "scripts/lib/prompt_helpers.luau",
    *(f"scripts/lib/ns_{name}.luau" for name in (
        "bag", "case", "collection", "flow", "garage", "motion", "phone", "pocket",
        "prompt", "props", "seed", "store", "supply", "trade", "van", "wallet")),
}
NIGHTSHIFT_FILES = NIGHTSHIFT_SCRIPTS | {
    "plugins/NightshiftPocket.asi", "licenses/KEROSENE-LICENSE.txt",
    "licenses/VISE.txt", "licenses/Luau.txt",
}
INSTALL = f"""Nightshift Lab for GTA VI 1.0.2.1, VODKA 0.8.1 and Windows x64
Offline story mode only. Back up your save and close the game before updating.

Requires an existing VISE {gm.VISE_VERSION} installation with vise-luau.asi enabled.
Extract to a temporary directory. Merge plugins, scripts and licenses beside
vodka.exe. Preserve the existing VISE loader, configuration and other mods.
Keep your existing scripts/lib/ns_seed.luau when updating. Copy the supplied
default seed only on a fresh install. Keep any imported inventory private.
"""


def _check_name(name):
    gm.require(re.fullmatch(r"[A-Za-z][A-Za-z0-9_-]{0,63}", name),
               "Choose a name starting with a letter, using up to 64 ASCII letters, digits, _ or -")
    gm.require(name.lower() not in ("legacy", "ns_seed", "bin", "obj", "gtamodsdevtools",
                                    "vise_test", "vise-luau", "nightshiftpocket") and
               not local_artifact(f"{name}/scripts/entry.luau"), f"Reserved project name: {name}")
    validate_names([f"scripts/{name}.luau"])


def create_directory(root: Path, name: str) -> Path:
    """Create a fresh project under mods/ for all supported templates."""
    _check_name(name)
    gm.require(name.lower() not in ("devtools", "nightshiftlab", "interaction"),
               f"Reserved project name: {name}")
    base = child(root, "mods")
    base.mkdir(exist_ok=True)
    gm.require(all(p.name.casefold() != name.casefold() for p in plain(base).iterdir()),
               f"Project path already exists: {name}")
    project = child(base, name)
    project.mkdir()
    return project


def new_mod(root: Path, name: str, author="GtaMods contributors", version="0.1.0") -> Path:
    """Create a Luau project without replacing any existing directory or file."""
    manifest = local_manifest.template(name, "luau", author, version)
    local_manifest.validate(manifest, name)
    project = create_directory(root, name)
    save(project / "gtamods.json", manifest)
    (project / "scripts").mkdir()
    (project / "tests").mkdir()
    marker = f"[{name}] Luau OK"
    files = {
        f"scripts/{name}.luau": f'vise.log("{marker}")\n',
        f"tests/{name}.test.luau": f'''local T = require("vise_test")

T.test("startup marker appears once", function()
    T.equal(T.log_count("{marker}"), 1)
end)
''',
        "README.md": f"""# {name}

A VISE {gm.VISE_VERSION} Luau mod for GTA VI 1.0.2.1 offline story mode on Windows x64.
Edit [the entry script](scripts/{name}.luau) and [the startup test](tests/{name}.test.luau)
together. Keep reusable modules in `scripts/lib/` and tests outside the runtime scripts.
List libraries and assets in [gtamods.json](gtamods.json). See [file rules](../../docs/manifests.md).

From the repository root, follow [the development guide](../../docs/development.md)
to set up VISE. Run `python -I -B tools/gtamods.py test {name}` after each change.
""",
    }
    for rel, text in files.items():
        with (project / rel).open("x", encoding="utf-8", newline="\n") as out:
            out.write(text)
    return project


def _members(record):
    names = set(record["files"])
    native = "kind" in record or "native_sha256" in record
    manifest = record.get("manifest")
    lab = record["mod"] == "NightshiftLab" and not native
    if manifest is not None:
        local_manifest.validate(manifest, record["mod"].split("/")[-1])
        gm.require(manifest["kind"] == ("hybrid" if lab else record.get("kind", "luau"))
                   and set(manifest["files"]) == (NIGHTSHIFT_FILES if lab else names)
                   and local_manifest.dependency_files(manifest["dependencies"]) <= names,
                   "Manifest and tested files disagree")
    if record["mod"] == "NightshiftLab" and not native:
        gm.require(names == gm.required_files() and NIGHTSHIFT_FILES <= names and
                   {n for n in names if n.startswith("scripts/")} == NIGHTSHIFT_SCRIPTS,
                   "Unexpected Nightshift stage, review the package file list")
        return NIGHTSHIFT_FILES

    validate_names(names)
    scripts = names
    if native:
        import local_native
        parts = record["mod"].split("/")
        for part in parts[:-1]:
            _check_name(part)
        local_native.check_name(parts[-1])
        plugin = f"plugins/{parts[-1]}.asi"
        kind = record.get("kind")
        passed = record.get("passed")
        digest = record.get("native_sha256")
        gm.require(kind in local_native.KINDS and type(passed) is int
                   and (passed == 1 if kind == "cpp" else passed >= 2),
                   "Missing native or Luau test evidence")
        empty = hashlib.sha256(b"").hexdigest()
        gm.require(isinstance(digest, str) and re.fullmatch(r"[a-f0-9]{64}", digest)
                   and digest != empty and record["files"].get(plugin) == digest,
                   f"Missing or changed native plugin: {plugin}")
        scripts = names - {plugin}
        if kind == "cpp":
            gm.require(not scripts, "Unexpected files in a C++ stage")
            return names
        gm.require(all(record["files"][s] != empty for s in scripts), "Empty hybrid script")

    if manifest and manifest["dependencies"]["vise"]:
        scripts = scripts - local_manifest.LICENSES
    gm.require(any(n.startswith("scripts/") and n.count("/") == 1 and n.endswith(".luau")
                   for n in scripts), "Missing Luau entry point")
    for name in scripts:
        local_manifest.check_runtime(record["mod"], name, manifest is not None)
    return names


def _entry(name):
    # ZipInfo uses a fixed timestamp. Pin the platform field for identical ZIPs on Linux and Windows.
    info = zipfile.ZipInfo(name)
    info.create_system = 0
    return info


def package(home: Path, run: Path) -> Path:
    """Write a reproducible ZIP and reuse an existing copy only if it is identical."""
    home = gm.external(home)
    stage, record = foundation_cli.receipt(home, run)
    parts = record["mod"].split("/")
    for part in parts:
        _check_name(part)
    members = _members(record)
    buffer = BytesIO()
    with zipfile.ZipFile(buffer, "w") as archive:
        for rel in sorted(members):
            data = plain(child(stage, rel)).read_bytes()
            gm.require(hashlib.sha256(data).hexdigest() == record["files"][rel],
                       f"File changed while packaging: {rel}")
            if rel == SEED:
                gm.require(default_seed(data),
                           "Cannot package a personalized Nightshift seed")
            archive.writestr(_entry(rel), data)
        if record["mod"] == "NightshiftLab":
            archive.writestr(_entry("INSTALL.txt"), INSTALL)

    data = buffer.getvalue()
    import local_archive
    gm.dependencies(home)
    local_archive.verify(home, data, record, members)
    folder = child(home, "packages")
    folder.mkdir(exist_ok=True)
    target = child(plain(folder), f"{parts[-1]}-{hashlib.sha256(data).hexdigest()[:16]}.zip")
    try:
        with target.open("xb") as out:
            out.write(data)
    except FileExistsError:
        gm.require(plain(target).read_bytes() == data, f"Conflicting package: {target}")
    return target
