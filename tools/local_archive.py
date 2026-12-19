"""Recheck the generated add-on in a fresh directory before publishing its ZIP."""
import hashlib
from io import BytesIO
from pathlib import Path
import stat
import tempfile
import zipfile

import gtamods as gm
import local_native
import local_package
from local_deploy import validate_names
from local_profiles import child, inventory


def _extract(data, stage, expected):
    with zipfile.ZipFile(BytesIO(data)) as archive:
        entries = archive.infolist()
        gm.require(len(entries) == len(expected) and set(archive.namelist()) == expected.keys(),
                   "Missing, duplicate or unexpected ZIP members")
        for entry in entries:
            gm.require(entry.orig_filename == entry.filename and
                       stat.S_IFMT(entry.external_attr >> 16) in (0, stat.S_IFREG),
                       "Expected an ordinary ZIP member")
            target = child(stage, entry.filename)
            target.parent.mkdir(parents=True, exist_ok=True)
            with target.open("xb") as out:
                out.write(archive.read(entry))
    gm.require(inventory(stage) == expected, "ZIP contents differ from the tested files")


def verify(home: Path, data: bytes, record: dict, members: set[str]) -> None:
    """Run the same offline hosts against the packaged bytes and original test suite."""
    home = gm.external(home)
    mod = gm.resolve_mod(record["mod"])
    kind = None if mod == gm.LAB else local_native.project_kind(mod)
    gm.require(kind == record.get("kind"), "Project kind changed since testing")
    validate_names(members)
    expected = {name: record["files"][name] for name in members}
    if mod == gm.LAB:
        expected["INSTALL.txt"] = hashlib.sha256(local_package.INSTALL.encode("utf-8")).hexdigest()

    def check_tests():
        gm.require(record.get("tests") == inventory(mod / "tests"),
                   "Missing or changed test inventory. Rebuild the project before packaging.")

    with tempfile.TemporaryDirectory(prefix="verify-", dir=home) as tmp:
        work = Path(tmp)
        stage = work / "stage"
        stage.mkdir()
        _extract(data, stage, expected)
        if kind in local_native.KINDS:
            if kind == "hybrid":
                check_tests()
            plugin = f"plugins/{mod.name}.asi"
            gm.require(plugin in expected and expected[plugin] == record.get("native_sha256"),
                       "Missing or changed packaged native plugin")
            log = work / "native.log"
            gm.run([home / "vendor" / gm.SDK / "bin/vise-sdk-host.exe", stage / plugin], log)
            local_native._check_host(log, mod.name)
            gm.require(inventory(stage) == expected, "ZIP contents changed during the native test")
        if kind != "cpp":
            check_tests()
            gm.check_luau(home, mod, work)
            check_tests()
            gm.require(inventory(stage) == expected, "ZIP contents changed during the Luau test")
