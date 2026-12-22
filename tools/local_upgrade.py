"""Rebuild one managed VISE profile from matching tested runs, retaining the old tree."""
from pathlib import Path
import shutil
import tempfile

import foundation_cli
import gtamods as gm
import local_deploy as deploy
import local_profiles as profiles


def _prepare(home, original, staged, baseline, files, hashes):
    runner = staged / "runner"
    runner.mkdir(parents=True)
    for rel, expected in baseline["files"].items():
        root = home / "vendor" / gm.BUNDLE if rel in profiles.VISE else original / "runner"
        source = profiles.plain(profiles.child(root, rel))
        target = profiles.child(runner, rel)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
        gm.require(gm.digest(target) == expected, f"Changed profile component: {rel}")
    profiles.save(staged / "profile.json", baseline)
    if files:
        plan = deploy.deploy(staged, files, hashes=hashes)
        gm.require(set(plan["create"]) == hashes.keys(), "Unexpected staged deployment plan")
        deploy.deploy(staged, files, hashes=hashes, apply=True)
    gm.require(profiles.inventory(runner) == baseline["files"] | hashes and
               deploy.deployed_projects(staged) == files.owners, "Staged profile mismatch")


def _publish(profile, staged, previous, original_files):
    # The complete old profile is retained. A system interruption between renames
    # leaves both directories together under the printed backup location.
    profiles.idle()
    gm.require(profiles.inventory(profile) == original_files, "Profile changed during upgrade")
    deploy._move_new(profile, previous)
    try:
        gm.require(profiles.inventory(previous) == original_files, "Profile changed during handoff")
        deploy._move_new(staged, profile)
    except BaseException:
        if not profile.exists():
            deploy._move_new(previous, profile)
        raise


def upgrade(home: Path, name: str, runs: list[Path], *, apply=False):
    gm.require(name in profiles.NAMES and name != "clean", "Choose a managed VISE profile")
    gm.dependencies(home)
    profiles.configuration(home)
    if apply:
        profiles.idle()
    original = profiles.check_profile(home, name, verify_deployments=True, for_rollback=True)
    before = profiles.inventory(original)
    old = profiles.load(original / "runner/vise-bundle.json")["version"]
    gm.require(old != gm.VISE_VERSION, f"Already using VISE {old}. Use deploy for mod changes.")
    gm.require(old in ("0.9.0", "0.9.1"), "Only verified VISE 0.9.0 or 0.9.1 profiles can be upgraded")
    gm.require(deploy.ownership_status(original) != "legacy",
               "Resolve legacy ownership with the previous tool version first")
    active = deploy.deployed_projects(original)
    files, hashes = foundation_cli.sources(home, runs)
    gm.require(files.owners.keys() == active.keys() == files.manifests.keys(),
               f"Supply a fresh tested run for every installed project: {sorted(active)}")
    for project, inventory in active.items():
        gm.require(inventory.keys() == files.owners[project].keys(),
                   f"Change file layout separately from the VISE upgrade: {project}")
    if deploy.SEED in hashes:
        gm.require(hashes[deploy.SEED] == gm.digest(original / "runner" / deploy.SEED),
                   "Keep the original inventory seed. Resolve seed differences separately.")
    baseline = profiles.load(original / "profile.json")
    pinned = profiles.vise_hashes(home)
    gm.require(pinned.keys() <= baseline["files"].keys(), "Incomplete previous VISE baseline")
    updated = baseline["files"] | pinned
    gm.require(not updated.keys() & hashes.keys(), "Cannot overwrite baseline files")
    expected = updated | hashes
    current = profiles.inventory(original / "runner")
    gm.require(current.keys() == expected.keys(), "Upgrade would change the installed file set")
    changed = sorted(k for k in expected if current[k] != expected[k])
    report = dict(profile=name, previous_version=old, version=gm.VISE_VERSION,
                  projects=sorted(active), replace=changed, applied=False, backup=None)
    if not apply:
        return report

    root = profiles.child(home, "profile-backups")
    root.mkdir(exist_ok=True)
    transaction = Path(tempfile.mkdtemp(prefix=f"{name}-{old}-", dir=profiles.plain(root)))
    previous, staged = transaction / "previous", transaction / "prepared"
    print(f"Upgrade workspace: {transaction}", flush=True)
    profiles.save(transaction / "before.json", before)
    _prepare(home, original, staged, {**baseline, "files": updated}, files, hashes)
    _publish(original, staged, previous, before)
    profiles.check_profile(home, name, verify_deployments=True)
    gm.require(deploy.deployed_projects(original) == files.owners, "Deployment ownership changed")
    gm.require(profiles.inventory(previous) == before, "Backup contents changed")
    report.update(applied=True, backup=str(previous))
    profiles.save(transaction / "upgrade.json", report)
    return report
