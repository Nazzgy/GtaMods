# InteriorObjRemove

Remove selected interior props and their supported collisions in offline GTA VI 1.0.2.1 story mode. This mod runs independently of [Motion](../Motion/README.md). It needs no camera, pose, NPC or animation scripts.

## Use a room

1. In [Kamovice](../../apps/Kamovice/README.md#remove-an-interior-prop), select the building and props, save your `.motionroom` project, wait for the collision scan and choose **Export VISE…**.
2. With the game closed, use the exported `scripts/InteriorObjRemove.luau` and `scripts/lib/interior_obj_remove.luau` together in an isolated offline runner. The export is self-contained. Kamovice can stay closed while playing.
3. If the export includes a `.zbn`, keep its path under `mods/stream/InteriorObjRemove/`. For a private placement use VISE 0.9.7 with the [bundled VFS module](../../apps/Kamovice/README.md#motion-managed-vfs) and enable stream overrides. Use a single `plugins/vise-vfs.asi`. Keep your existing configuration files.
4. Verify the walking route, stairs, doors and nearby furniture. Check `[InteriorObjRemove]` messages in `vise.log`. The guard withdraws a hide after an unresolved hit. Line tests sample the volume and cannot guarantee clearance on every route.

**Ctrl+Shift+I** toggles script-only edits. Static collision files take effect at startup. Stop the game and remove the matching scripts and bounds together before reverting or switching projects. A stock-name bounds override can affect other buildings. An `addon/mlo_*.zbn` targets one placement. See [collision and restoration](../../apps/Kamovice/README.md#collision-and-restoration).

## Build and test independently

The [manifest](gtamods.json) targets VODKA 0.8.1 and the repository's VISE 0.9.5 Luau host. After [first setup](../../docs/development.md#first-setup), run from the checkout root.

```powershell
python -I -B tools/gtamods.py test InteriorObjRemove
if ($LASTEXITCODE) { throw 'InteriorObjRemove tests failed' }
$build = python -I -B tools/gtamods.py build InteriorObjRemove --json | ConvertFrom-Json
if ($LASTEXITCODE) { throw 'InteriorObjRemove build failed' }
python -I -B tools/gtamods.py package $build.projects.InteriorObjRemove.run
if ($LASTEXITCODE) { throw 'InteriorObjRemove package failed' }
```

The ZIP contains the runtime and a [default entry](scripts/InteriorObjRemove.luau) with an empty selection. It makes no world changes by itself. **Do not unpack it over a configured room.** The editor generates the entry for your selected props and includes VFS, its license and any required collision data. Keep personal projects and generated resources outside this repository.

## Upgrading from Motion

Saved `.motionroom` projects keep their format. Older exports work as a complete set. To switch, close the game, remove the previous export's entry, library and matching bounds, then install the new Kamovice export. Never run the old and new entries together.

If a managed profile already owns any of these files, preview [rollback](../../docs/profiles.md#restore-an-isolated-profile) and review all affected owners before replacing the old deployment. The CLI rejects obsolete paths and changes to managed files. Keep the editor's generated entry separate from a managed default entry.
