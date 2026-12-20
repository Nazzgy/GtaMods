# Development evidence

Use [Graphify for source relationships and REA when needed](analysis.md). Record the checkout revision and its local changes. For artifact-specific claims include a digest and the observed build identity.

Use this register to find an existing implementation, its tests and the limit of each result. The shared target is Windows x64, offline story mode, GTA VI 1.0.2.1, VODKA 0.8.1 and VISE 0.9.1. [Nightshift Lab](../mods/NightshiftLab/README.md) pairs its 0.4.3 entry script with Nightshift Pocket 0.4.1. The [specification](../mods/NightshiftLab/SPEC.md) defines gameplay acceptance.

## Evidence register

**Portable paths, verified offline.** With the local changes on `d62dd6d`, [path discovery](development.md#local-paths) followed a renamed checkout with spaces, accented letters and Japanese characters from a separate working directory. Both the derived home and an explicit checkout-relative home resolved correctly. A relocated launcher configuration selected the same runner, game, cache and data directories. The four Luau projects passed 59 checks, Nightshift passed 66 checks plus CTest, and fresh native and hybrid projects passed SDK and ZIP checks. The [profile fixtures](../tools/tests/test_profiles.py) also use a separate game location. These checks did not move a real game or start it.

The platform covers the offline CLI, templates, shared modules, developer profiles and diagnostics. Nightshift Lab is one integration project. Its gameplay outcomes are tracked separately and do not determine whether the toolkit is ready for another mod.

| Status | What supports the claim |
| --- | --- |
| **Observed live** | A specific session produced the named observation. Identify the signal, such as a log marker, a rendered frame or an interaction. |
| **Verified offline** | A repeatable test passed with simulated game responses, a test host or synthetic logs. |
| **Source only** | The implementation contains the described path. Execution still needs checking. |
| **Unverified** | The named outcome needs direct evidence. |
| **Known issue** | Prior evidence documents a failure mode. Keep its trigger and regression check together. |

### VISE 0.9.1 upgrade

| Status | Check | Scope |
| --- | --- | --- |
| Verified offline | On the upgrade based on `d62dd6d`, [setup and verify](development.md#first-setup) checked both 0.9.1 Windows archives. The versioned SDK directory coexisted with 0.9.0. | The archive still uses `VISE-Offline-Luau-0.1.0-windows-x64` internally. [Setup tests](../tools/tests/test_gtamods.py) cover independent installations and changed extracted files. |
| Verified offline | The four platform projects passed 56 Luau tests and Nightshift passed 66 plus CTest. The [ZIP verifier](../tools/local_archive.py) repeated the Luau checks on extraction. Fresh Luau, C++ and hybrid builds packaged twice from each tested run produced matching ZIPs. | The add-ons use the existing flat layout. The [one-folder format](manifests.md#package-formats-in-vise-091) has separate runtime semantics. |
| Verified offline | [Upgrade tests](../tools/tests/test_upgrade.py) cover replacing all owners together, preserving old journals, rejecting changed inputs and restoring the previous profile if activation fails. | The [profile upgrade](profiles.md#upgrade-vise-from-090-to-091) preserved all three backups and left the stock clean profile unchanged. |

### VISE 0.9.1 live verification

On 2026-12-20, local changes on `d62dd6d`, Windows x64, Series X settings, 2560×1440, hardware RT, RTX 4070 Ti SUPER, driver 621.40. Each disposable run used `--title-a --hud-dx12 --frames --close`. The latest bootstrap and all eight pinned VISE components matched 0.9.1. Installed scripts and plugins matched their tested runs.

| Check | Result | Scope |
| --- | --- | --- |
| [DevTools](../mods/DevTools/README.md) in `authoring` | 35 s hold, 121.1 s total, 39 consecutive samples, 7 diagnostics and 1,228 HUD callbacks. | The first frame showed loading. The last showed the player leaning against a car. |
| Standard [walk](movement.md) in `development` and `regression` | Both runs stopped at 109.3 s with 0.324 units of displacement, below 0.5. Both acknowledged the marker once. | The first input released the idle pose. Keep these failed walks separate from the prepared scenario. |
| Late spawn in `development` | With `--release-idle` the player walked 1.375 units, but the marker remained at the loading position and the run failed after 111.4 s. [Interaction 0.1.1](../examples/Interaction/README.md) detected the early jump on replay with the same save and input. | [The regression test](../examples/Interaction/tests/late_spawn.test.luau) failed before the fix. The updated platform passed 59 offline checks, including 29 for Interaction. |
| Prepared walks in `development` and `regression` | With `--scenario walk --release-idle --ack-marker axis --hold 20 --timeout 200` both passed in 112.4 and 112.3 s. Each recorded one confirmation after 316 and 308 ms respectively. Displacements were 1.345 and 1.354 units. | Matching input, save and build hashes. [Functional comparison](regression.md) returned `stable`. [Frame comparison](scene.md) passed at 0.027377 against 0.08. This covers the axis gesture and renderer, not R3, the final VISE overlay or mission gameplay. |
| Shutdown and integrity | All six processes closed with code 0 and the original files remained unchanged. | VODKA reported an incomplete title suspension each time. Persistence in the temporary session was not verified. |

### Live checks after the DevTools and Interaction update

Tested on 2026-12-20 from clean `main` at `dc917cd` on Windows x64, GTA VI 1.0.2.1, VODKA 0.8.1 and VISE 0.9.0. All runs used the Series X profile, 2560×1440, hardware RT and an RTX 4070 Ti SUPER with driver 621.40. Session hashes matched the tested scripts. All runs used `--title-a --hud-dx12 --frames --close` in disposable copies.

| Check | Observation | Scope |
| --- | --- | --- |
| [DevTools](../mods/DevTools/README.md) to [readiness](profiles.md#run-and-inspect) | `authoring` passed after 122.2 s with a 35 s hold, 38 consecutive samples, 7 diagnostics and 1,249 HUD callbacks. | The first frame still showed loading. The last showed the player indoors. Renderer frames precede the VISE overlay. |
| [Interaction hold](../examples/Interaction/scripts/lib/interaction_axis.luau) to [marker confirmation](movement.md#optional-interaction) | `development` and `regression` both passed `--scenario walk --ack-marker axis --timeout 200 --hold 20` in 112.4 s and 112.3 s. Each logged one confirmation after 332 ms and 317 ms respectively. Displacements were 0.977 and 0.910 world units. | Same save and input hashes. Both players settled after release. The [functional comparison](regression.md) returned `stable` with zero script, read or diagnostic errors. This covers the axis gesture only. |
| [Renderer comparison](scene.md) | Each run passed its own frame checks. The two final walk frames differed by 0.265357 against the 0.08 limit. | The reference check failed. The camera angles differed and the final sampled positions were 0.216 world units apart. |
| [Controlled shutdown](profiles.md#run-and-inspect) | All three processes closed with code 0. Final logs reported `ended`. Original files and post-update profile inventories were unchanged. | VODKA reported a suspension timeout on each exit. Persistence inside the temporary sessions was not tested. |

### DevTools and session readiness

**Offline follow-up to the [environment audit](https://github.com/Nazzgy/GtaMods/issues/1).** Hello, DevTools, Interaction and PhoneNotes passed 56 VISE checks in their stages and again after extraction. Generated Luau, native and hybrid projects reproduced their ZIPs from the same runs. A Luau fixture used the declared `math_helpers` library and a JSON resource. A fresh authoring baseline passed integrity checks. Two actual tested stages installed and rolled back in a synthetic runner. No game was launched for these checks.

The five packaging and deployment cases and six log simulations from the audit of `a8bcd4f` no longer reproduced. [Manifest checks](../tools/tests/test_manifest.py), [ownership tests](../tools/tests/test_ownership.py) and [runtime checks](../tools/tests/test_runtime_audit.py) cover these paths in CI. A clean shutdown verdict requires observations from the current session. Earlier live observations below predate these changes.

**Verified offline.** An isolated authoring fixture with only the tools, shared modules, DevTools and examples passed 51 tests across the four default projects. New Luau, C++ and hybrid projects built and packaged without the Nightshift source tree. The authoring profile matched all five tested DevTools files, with no gameplay script or companion plugin installed.

The [offline checks](../mods/DevTools/README.md#check-the-probe-offline) exercise the staged Luau probe, [shared snapshot reader](../shared/README.md) and synthetic Python sessions. See [the launch procedure](profiles.md) for the corresponding live checks.

| Status | Producer and consumer | What the evidence covers |
| --- | --- | --- |
| Verified offline | [VISE tick probe](../mods/DevTools/scripts/GtaModsDevTools.luau) → [schema 1](../mods/DevTools/README.md#telemetry-schema-1) | [Lifecycle tests](../mods/DevTools/tests/lifecycle.test.luau) show that a missing or stale player stops entity reads. [Sample tests](../mods/DevTools/tests/sample.test.luau) cover optional values and recovery after a bad clock reading. |
| Verified offline | VISE samples and VODKA FPS lines → [log reader](../tools/local_telemetry.py) | [Synthetic sessions](../tools/tests/test_telemetry.py) exercise startup boundaries, stale samples, reloads, missing markers, malformed records and shutdown. FPS summaries describe the host log intervals. |
| Observed live | [Nightshift entry](../mods/NightshiftLab/scripts/NightshiftLab.luau) → [startup checker](../tools/gtamods.py) | Windows x64, development profile with local changes on `a24d059`. The 22-second hold recorded a ready player/save, phone registration, five contacts, wallet availability and a garage blip. UI visibility, input handling and payouts remain separate checks. |
| Known issue | VISE frame generation safe mode → no HUD callbacks | With the automatic policy a 150-second isolated run produced 73 player samples with zero HUD callbacks. With `--hud-dx12` the counter advanced through 15- and 22-second holds. This is a compatibility observation, not an FPS comparison. |
| Observed live | Loading scene → early player readiness | An early VODKA frame still showed a loading tip after player readiness. Check the post-hold image before making scene claims. The [automated test](profiles.md) records callback progress separately from pixels. |
| Observed live | Isolated title input → loaded street scene | On 2026-12-19, Windows x64, local changes on `a24d059`, one unattended launch timed out at the title after 225 seconds. A new copy with `--title-a --hud-dx12 --frames --close --hold 35 --timeout 160` reached readiness and passed at 110 seconds. A post-hold VODKA frame showed the character on a populated street. 38 samples and 1,957 HUD callbacks were recorded with no script, read or parse errors. This verifies one startup sequence only. |
| Known issue | Window close → title suspension | The process exited with code 0 and the original profile hashes matched. VODKA logged that suspension did not finish in time. This test makes no claim about saving progress inside the disposable run. |
| Observed live | [Entity and vehicle helpers](../shared/README.md) → [diagnostic records](../mods/DevTools/README.md) | The on-foot probe returned a player model hash and identified the sample vehicle model as valid and not resident. The VISE profiler supplied per-script timings. Reading a vehicle occupied by the player has only been checked offline. |
| Observed live | [Interaction marker](../examples/Interaction/README.md) → [walk check](movement.md) | Windows x64, isolated regression profile with local changes on `6a1ec2b`. Run `launch regression --scenario walk --ack-marker axis --title-a --hud-dx12 --frames --close --timeout 200 --hold 20`. In 112.3 seconds the marker confirmed one 331 ms hold with 1.666 units of measured displacement. The final street frame passed a coarse comparison to another capture (0.055792 mean absolute difference on normalized grid cells). |
| Known issue | Spawn transition → proximity and sampling | Early coordinates can leave the marker out of range. Require seven stable on-foot observations before anchoring. One-second polling also misclassified a response near a timing boundary. The walk check now calibrates at 80 ms intervals. The separate R3 input path has no live confirmation. |
| Unverified | HUD callback count → visible VISE overlay | A rising counter only establishes callback activity. Verify the actual overlay separately in the [live checklist](live-verification.md#gameplay-checklist). |

### Nightshift gameplay

The [offline Nightshift run](development.md#routine-checks) for 0.4.3 passed 89 staged Luau cases and the native CTest `guarded_grant`. The separate LabDebug test run passed 11 cases.

| Status | Producer and consumer | What the evidence covers |
| --- | --- | --- |
| Verified offline | [Phone](../mods/NightshiftLab/scripts/lib/ns_phone.luau) and [station prompts](../mods/NightshiftLab/scripts/lib/ns_prompt.luau) → [flow](../mods/NightshiftLab/scripts/lib/ns_flow.luau) | A [contact selection](../mods/NightshiftLab/tests/phone.test.luau) queues a request. [Confirmation tests](../mods/NightshiftLab/tests/flow.test.luau) reject stale offers, another character and positions outside the station. |
| Verified offline | [Motion](../mods/NightshiftLab/scripts/lib/ns_motion.luau) and [handheld case](../mods/NightshiftLab/scripts/lib/ns_case.luau) → player gesture and prop | [Movement tests](../mods/NightshiftLab/tests/motion.test.luau) cancel the gesture on input. [Case tests](../mods/NightshiftLab/tests/case.test.luau) cover delayed spawns and actor changes. |
| Verified offline | [Workbench pickup](../mods/NightshiftLab/scripts/lib/ns_props.luau) and [carried bag count](../mods/NightshiftLab/scripts/lib/ns_bag.luau) → [collection](../mods/NightshiftLab/scripts/lib/ns_collection.luau) | [Collection tests](../mods/NightshiftLab/tests/collection.test.luau) retire a disappeared pickup once and require removal before splitting. Disappearance alone cannot confirm delivery. [Bag tests](../mods/NightshiftLab/tests/bag.test.luau) exclude stored vehicle inventory. |
| Verified offline | [Luau trade](../mods/NightshiftLab/scripts/lib/ns_trade.luau) → `nightshift.pocket.v1` → [native plugin](../mods/NightshiftLab/native/plugin.cpp) → `nightshift.pocket.reply.v1` | [Native test](../mods/NightshiftLab/native/pocket_test.cpp) covers registration, rejection with no supported target and cleanup. [Trade tests](../mods/NightshiftLab/tests/trade.test.luau) require a changed pocket count before charging wages. A queue reply alone cannot confirm delivery. |
| Verified offline | [Save journal](../mods/NightshiftLab/scripts/lib/ns_store.luau) → [wallet](../mods/NightshiftLab/scripts/lib/ns_wallet.luau) | [Save tests](../mods/NightshiftLab/tests/store.test.luau) isolate generations and block replay of interrupted payments. [Wallet tests](../mods/NightshiftLab/tests/wallet.test.luau) check the cash balance independently of HUD refresh. |
| Known issue | Looping grip → walking interrupted | The [specification](../mods/NightshiftLab/SPEC.md#acceptance-checks) records this on 1.0.2.1. Keep the gesture short and retest immediate movement after taking supplies. |
| Known issue | Collectible display props → duplicate loot | The [prior live finding](../mods/NightshiftLab/SPEC.md#acceptance-checks) explains why a display cannot serve as a stock counter. [Prop tests](../mods/NightshiftLab/tests/props.test.luau) cover repeated scene updates after collection. |
| Observed live | Story-mode Fence → inventory and bank | Tyrone's sale removed one brick and paid the full offer to the bank. Pocket cash was unchanged. The [trade layer](../mods/NightshiftLab/scripts/lib/ns_trade.luau) rejects custom sales. |

### Phase one on VISE 0.9.1

The supervised test used [a6f519a](https://github.com/Nazzgy/GtaMods/commit/a6f519ab5f88e54330f6039572b5faaf6c4508cc), Nightshift 0.4.3, a disposable development profile, local diagnostic scripts and a virtual SDL controller. Debug moves shortened travel between locations. The phone, final approach, station prompts and sale were observed separately. A player helped with a hostile resident, keyboard input, finding the apartment and confirming the sale.

| Observed result | Evidence and limits |
| --- | --- |
| Phone and entry | The waypoint matched the side entrance within one metre. Break Open allowed entry. The lock and resident returned after a reload. Both the cooler purchase and the workbench pickup prompts appeared. |
| Three manual saves during one session | Reloading before collection restored a single waiting brick. After collection the personal vehicle held one bag with one brick. After sale the bank retained the payment, the carried count was zero and the bench remained empty. |
| Credit Check | Tyrone offered $1,200 inside his apartment. After the handoff the bank rose by $1,200 and pocket cash did not change. The earlier pickup value was a loot estimate. Other Fences or story slots may differ. |
| Storage | A physical Shift + E and virtual A + D-pad right each stored two baggies in independent runs. Loading a manual save restored two stored baggies and an empty pocket. Withdrawing delivered two once. Physical controller timing remains unverified. |
| Thrillbillies | Jason filled one Stash Bag with eight bricks and a second with eight more. The 17th remained on the bench through repeated attempts at Cocaine (Full). A virtual D-pad right split raised the pocket count from three to five and left 16 carried bricks. This earlier story slot was used for capacity only. |
| Diagnostics | LabDebug reached the upper walkway from the lab. The virtual pad's LT, RT, combined presses and neutral release passed a separate SDL check. The trigger extension was built after the game started. It was not used for this sale. |

The original settings and save hashes matched after normal exit. VODKA again logged a suspension timeout on close. That message alone does not establish a save failure.

### Earlier storage and pickup checks for 0.4.3

Two disposable story sessions used VISE 0.9.0 with local changes on `86948b3` before the project layout changed. The test scripts supplied some actions directly to the flow handler. No test scripts or debug positions belong in the regular package.

- **Observed live.** A scheduled VODKA controller press at the stock pickup changed the carried bag and brick counts from zero to one. Two later presses opened lab status. The displayed loot value was $1,200 and the pocket cash balance stayed unchanged. A Fence sale remains unverified.
- **Observed live with scripted input.** A kit cost $80. The player walked carrying the case. On-time and late batches scored 100 and 49. Storing a two-baggie split left three in the pocket and two at the lab. After reloading the script, withdrawing both left five in the pocket and zero in storage. A repeat did not duplicate them. This did not test a full story save reload or physical key bindings.
- **Observed live with scripted input.** A full pocket sent two new baggies to storage. A worker then consumed one kit, added two more and earned $45. In a separate shift, leaving the lab after one completed delivery stopped the next batch without another charge.
- **Observed live.** The item database returned a maximum of five for Coke Baggie in the pocket slot. Keep extra items in storage. The native plugin reserves request codes 71 through 74 for bag operations.
- **Known site issue.** The side door was locked and the occupant turned hostile. Check access and occupancy on separate saves before selecting a permanent starter site.
- **Known debug issue.** A player can appear ready during loading and fall through an unstreamed floor. [LabDebug](../mods/LabDebug/README.md) now checks the loading screen and two floor readings before moving. All three positions worked once the room was loaded. The rejected startup case is covered by offline tests.

## Repeatability on Windows x64

The [platform tracker](https://github.com/Nazzgy/GtaMods/issues/1) separates automated scenarios from the full gameplay checklist. The following observations apply to VODKA 0.8.1 and VISE 0.9.0, Series X settings, 2560×1440, hardware RT and an RTX 4070 Ti SUPER. They used isolated profiles, the same saved profile contents, an explicit title input, DX12 HUD mode and a shared shader cache.

| Check | Result | Limits |
| --- | --- | --- |
| Paired walk and Interaction marker | The regression and development copies ran the same code later published as `efed151`. Both satisfied the timing checks in 112.3 and 112.4 seconds. The script reported one confirmation per run after 331 and 323 ms. Measured displacements were 1.666 and 0.907 world units. | The functional comparator returned `stable`. Matching input plans do not guarantee identical paths or framerate. |
| Renderer reference | Both captures showed the same street. The camera, traffic and final position differed. The pair exceeded the 0.08 coarse image limit with a normalized difference of 0.108025. | The reference check failed. The threshold was retained. A functional pass cannot override an image mismatch. |
| Script diagnostics | The VISE profiler returned script timings. Entity model and vehicle asset checks produced a valid on-foot observation with no diagnostic errors. | The model query reports validity and residency separately. No vehicle entry was exercised. |
| Extended idle baseline | On `efed151` the regression profile sustained the readiness criteria for 120 seconds after startup, with 122 player samples and 24 diagnostic samples. The process exited with code 0 after 197.4 seconds total. | This is an idle observation, not a long gameplay session. The shutdown log still noted a suspension timeout. Original hashes matched. |

Use the [walk procedure](movement.md), [regression criteria](regression.md) and [frame checks](scene.md) to reproduce these observations. The checks do not establish the garage route, purchase, pickup, inventory, sale or save/reload behavior.

To repeat the extended baseline, use `launch regression --title-a --hud-dx12 --frames --close --timeout 285 --hold 120`. Then run the identical command with `development` after the first process has exited. Use `regress` on the two run folders. Record paired outcomes, including failures, in the tracker.

## Add evidence

1. Choose one observable claim per row. Name the producer, consumer, target versions and source revision, including relevant local edits. Link to the owning code and the smallest reproducible test or checklist.
2. Record the command or scenario, expected signal, result and remaining gap. For a live observation include the profile, duration and evidence type. Keep offline checks when adding a live result.
3. Keep raw logs, coordinates, saves, screenshots, machine paths and generated artifacts private. Share a sanitized summary. When a build changes, retain the old scope until the check has been repeated.
