# CarryLab

A one-shot GTA VI story-mode experiment for [#3](https://github.com/Nazzgy/GtaMods/issues/3). Use a disposable copy of the isolated **authoring** profile with DevTools. Never install this test in a player's regular runner. It recognizes the timed analog pulse used by this test, so manual input during the arming window can also start it.

See [Continuing CarryLab](CONTINUATION.md) for verified results, open questions and the next experiment after parking.

## Repeat the test

From the repository root, verify [profile setup](../../docs/profiles.md) and make sure no other game session is running. Keep the controller idle. The game must reach a controllable outdoor scene before the timed input.

```powershell
python -I -B tools/gtamods.py doctor --mode live
if ($LASTEXITCODE) { throw 'Check the live setup' }
$build = python -I -B -X utf8 tools/gtamods.py build CarryLab --json | ConvertFrom-Json
if ($LASTEXITCODE) { throw 'Build failed' }
$stage = $build.projects.CarryLab.run
python -I -B tools/gtamods.py deploy authoring $stage
```

Check the preview first. Apply only the expected CarryLab changes. Keep the existing DevTools deployment.

```powershell
python -I -B tools/gtamods.py deploy authoring $stage --apply
if ($LASTEXITCODE) { throw 'Deployment failed' }
python -I -B tools/gtamods.py launch authoring --scenario carry --title-a --frames --hud-dx12 --hold 110 --timeout 225 --close
```

## Read the evidence

Read the exact run directory printed at launch. Check `result.json` for shutdown, exit code and the original-file check. The `carry` section describes telemetry only. `recorded` means every phase was sampled. `signals_passed` checks knockout, recovery, a link to the same NPC during movement, heading change and release. Check the renderer frames against the `[CarryLab]` timestamps in `runner/vise.log`. Keep both private. A missing subject, missing samples or failed gameplay signals must be investigated even if the runner started correctly.

1. Select one living, on-foot human outside a mission. Exclude the player and police. If no target is found, request one ambient civilian and verify its model. Place the subject near the player before recording movement.
2. Observe the knockout, positive health and return to normal posture. A task request, ragdoll or history flag alone is insufficient. Mark forced task cleanup separately from spontaneous recovery.
3. Repeat the knockout. The fixed controller replay holds Y for the stock **Pick Up** prompt, walks, turns, stops and holds X for **Drop**. In the ground trial the script only observes from the pickup window onward. It does not force an attachment or play a substitute animation. The prompt depends on proximity and the available action.
4. Compare both actors during the walk, turn, stop and release. Reject visual separation, clipping through the ground, frozen controls, or an NPC that stays attached. Check the same NPC again after recovery. Use the separate vehicle scenarios below to test a handoff.

## Closed-trunk driving trials

Use the same isolated authoring profile, verified script and outdoor starting save. Run separately.

```powershell
python -I -B tools/gtamods.py launch authoring --scenario trunk-drive --title-a --frames --hud-dx12 --close --hold 185 --timeout 305
python -I -B tools/gtamods.py launch authoring --scenario drive-wake --title-a --frames --hud-dx12 --close --hold 185 --timeout 305
```

Both routes repeat the ground recovery and second knockout, stow the NPC, then close the lid. A short directional pulse selects the experiment. After verifying the closed compartment and the passenger's attachment, the script requests driver entry and the game's wandering drive task. A logged driver-only seating fallback is available if entry stalls. No script assigns the transported civilian a seat, tells them to flee, or opens the trunk on the road.

- **trunk-drive** leaves the second knockout untouched.
- **drive-wake** requests removal of the second knockout once, only while the driver is in the correct car, the target remains in the closed trunk and three consecutive speed samples exceed 6 m/s.

Inspect `carry.drive` in the local report. The first clear KO flag, the NPC's health, attachment, lid angle, fleeing and running are separate signals. A cleared flag alone cannot establish visible behavior inside an opaque trunk. A separation alone cannot establish an intentional escape. Check frames and telemetry together. The sampled path sums planar displacements, so it differs from maximum displacement. The timings are relative to the trial start.

## Vehicle trials

Use the same tested CarryLab build and isolated profile. Run one command at a time, keeping the controller idle. The short stick pulse selects a route. The existing `carry` command still runs the original ground test.

```powershell
python -I -B tools/gtamods.py launch authoring --scenario trunk --title-a --frames --hud-dx12 --hold 117 --timeout 235 --close
python -I -B tools/gtamods.py launch authoring --scenario trunk-cycle --title-a --frames --hud-dx12 --hold 130 --timeout 250 --close
python -I -B tools/gtamods.py launch authoring --scenario front-seat --title-a --frames --hud-dx12 --hold 117 --timeout 235 --close
python -I -B tools/gtamods.py launch authoring --scenario passenger --title-a --frames --hud-dx12 --hold 117 --timeout 235 --close
```

These routes assume the same open curb and camera as the original walk. Before the second knockout, the script returns the same civilian to the test position. It adjusts the player heading during approach. After the game confirms the civilian is being carried, the script requests a four-door Stanier G2 through VISE. It verifies the model near the requested location. Car placement is test setup. The game controls pickup, storage and entry. No call assigns an NPC to a seat or attaches one to the car.

The `trunk` route opens the lid with Y, then taps X for **Clear & Stow Body**. This can discard items. The `trunk-cycle` route also requests close, reopen and **Remove Body**. Only use these scenarios with the disposable car. The `front-seat` route targets the front passenger door and `passenger` targets the right rear door. A held Y tests the entry interaction.

Read the `carry.vehicle` block in the private result and compare it with the frames. `actor` and `npc` in the vehicle samples use car-relative coordinates. `seat` checks the same NPC in each slot. `playerIn` records the player independently. Opening the lid, dropping the civilian on the ground or entering alone is insufficient. Verify the destination visually and record each handoff separately. The observer uses passenger slot 0 for the front and slot 2 for the right rear. It requires three or more samples at the requested seat. For the trunk, it checks that the NPC left the player, is linked to this vehicle behind the seats, and does not occupy a seat. A cycle also requires the lid to close and reopen and the NPC to return to the carrier. The fixed inputs cannot adapt to a changed camera, another vehicle or an unrelated prompt.
