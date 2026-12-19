# Development evidence

Use this register to find an existing implementation, its tests and the limit of each result. The shared target is Windows x64, offline story mode, GTA VI 1.0.2.1, VODKA 0.8.1 and VISE 0.9.0. [Nightshift Lab](../NightshiftLab/README.md) pairs its 0.4.2 entry script with Nightshift Pocket 0.4.1. The [specification](../NightshiftLab/SPEC.md) defines gameplay acceptance.

## Evidence register

| Status | What supports the claim |
| --- | --- |
| **Observed live** | A specific session produced the named observation. Identify the signal, such as a log marker, a rendered frame or an interaction. |
| **Verified offline** | A repeatable test passed with simulated game responses, a test host or synthetic logs. |
| **Source only** | The implementation contains the described path. Execution still needs checking. |
| **Unverified** | The named outcome needs direct evidence. |
| **Known issue** | Prior evidence documents a failure mode. Keep its trigger and regression check together. |

### DevTools and session readiness

The [offline checks](../DevTools/README.md#check-the-probe-offline) exercise the staged Luau probe, [shared snapshot reader](../shared/README.md) and synthetic Python sessions. See [the launch procedure](profiles.md) for the corresponding live checks.

| Status | Producer and consumer | What the evidence covers |
| --- | --- | --- |
| Verified offline | [VISE tick probe](../DevTools/scripts/GtaModsDevTools.luau) → [schema 1](../DevTools/README.md#telemetry-schema-1) | [Lifecycle tests](../DevTools/tests/lifecycle.test.luau) show that a missing or stale player stops entity reads. [Sample tests](../DevTools/tests/sample.test.luau) cover optional values and recovery after a bad clock reading. |
| Verified offline | VISE samples and VODKA FPS lines → [log reader](../tools/local_telemetry.py) | [Synthetic sessions](../tools/tests/test_telemetry.py) exercise startup boundaries, stale samples, reloads, missing markers, malformed records and shutdown. FPS summaries describe the host log intervals. |
| Observed live | [Nightshift entry](../NightshiftLab/scripts/NightshiftLab.luau) → [startup checker](../tools/gtamods.py) | Windows x64, development profile with local changes on `a24d059`. The 22-second hold recorded a ready player/save, phone registration, five contacts, wallet availability and a garage blip. UI visibility, input handling and payouts remain separate checks. |
| Known issue | VISE frame generation safe mode → no HUD callbacks | With the automatic policy a 150-second isolated run produced 73 player samples with zero HUD callbacks. With `--hud-dx12` the counter advanced through 15- and 22-second holds. This is a compatibility observation, not an FPS comparison. |
| Observed live | Loading scene → early player readiness | An early VODKA frame still showed a loading tip after player readiness. Check the post-hold image before making scene claims. The [automated test](profiles.md) records callback progress separately from pixels. |
| Observed live | Isolated title input → loaded street scene | On 2026-12-19, Windows x64, local changes on `a24d059`, one unattended launch timed out at the title after 225 seconds. A new copy with `--title-a --hud-dx12 --frames --close --hold 35 --timeout 160` reached readiness and passed at 110 seconds. A post-hold VODKA frame showed the character on a populated street. 38 samples and 1,957 HUD callbacks were recorded with no script, read or parse errors. This verifies one startup sequence only. |
| Known issue | Window close → title suspension | The process exited with code 0 and the original profile hashes matched. VODKA logged that suspension did not finish in time. This test makes no claim about saving progress inside the disposable run. |
| Observed live | [Entity and vehicle helpers](../shared/README.md) → [diagnostic records](../DevTools/README.md) | The on-foot probe returned a player model hash and identified the sample vehicle model as valid and not resident. The VISE profiler supplied per-script timings. Reading a vehicle occupied by the player has only been checked offline. |
| Observed live | [Interaction marker](../examples/Interaction/README.md) → [walk check](movement.md) | Windows x64, isolated regression profile with local changes on `6a1ec2b`. Run `launch regression --scenario walk --ack-marker axis --title-a --hud-dx12 --frames --close --timeout 200 --hold 20`. In 112.3 seconds the marker confirmed one 331 ms hold with 1.666 units of measured displacement. The final street frame passed a coarse comparison to another capture (0.055792 mean absolute difference on normalized grid cells). |
| Known issue | Spawn transition → proximity and sampling | Early coordinates can leave the marker out of range. Require seven stable on-foot observations before anchoring. One-second polling also misclassified a response near a timing boundary. The walk check now calibrates at 80 ms intervals. The separate R3 input path has no live confirmation. |
| Unverified | HUD callback count → visible VISE overlay | A rising counter only establishes callback activity. Verify the actual overlay separately in the [live checklist](live-verification.md#gameplay-checklist). |

### Nightshift gameplay

The [offline Nightshift run](development.md#routine-checks) passed 66/66 staged Luau cases and the native CTest `guarded_grant`.

| Status | Producer and consumer | What the evidence covers |
| --- | --- | --- |
| Verified offline | [Phone](../NightshiftLab/scripts/lib/ns_phone.luau) and [station prompts](../NightshiftLab/scripts/lib/ns_prompt.luau) → [flow](../NightshiftLab/scripts/lib/ns_flow.luau) | A [contact selection](../NightshiftLab/tests/phone.test.luau) queues a request. [Confirmation tests](../NightshiftLab/tests/flow.test.luau) reject stale offers, another character and positions outside the station. |
| Verified offline | [Motion](../NightshiftLab/scripts/lib/ns_motion.luau) and [handheld case](../NightshiftLab/scripts/lib/ns_case.luau) → player gesture and prop | [Movement tests](../NightshiftLab/tests/motion.test.luau) cancel the gesture on input. [Case tests](../NightshiftLab/tests/case.test.luau) cover delayed spawns and actor changes. |
| Verified offline | [Workbench pickup](../NightshiftLab/scripts/lib/ns_props.luau) and [carried bag count](../NightshiftLab/scripts/lib/ns_bag.luau) → [collection](../NightshiftLab/scripts/lib/ns_collection.luau) | [Collection tests](../NightshiftLab/tests/collection.test.luau) retire a disappeared pickup once and require removal before splitting. Disappearance alone cannot confirm delivery. [Bag tests](../NightshiftLab/tests/bag.test.luau) exclude stored vehicle inventory. |
| Verified offline | [Luau trade](../NightshiftLab/scripts/lib/ns_trade.luau) → `nightshift.pocket.v1` → [native plugin](../NightshiftLab/native/plugin.cpp) → `nightshift.pocket.reply.v1` | [Native test](../NightshiftLab/native/pocket_test.cpp) covers registration, rejection with no supported target and cleanup. [Trade tests](../NightshiftLab/tests/trade.test.luau) require a changed pocket count before charging wages. A queue reply alone cannot confirm delivery. |
| Verified offline | [Save journal](../NightshiftLab/scripts/lib/ns_store.luau) → [wallet](../NightshiftLab/scripts/lib/ns_wallet.luau) | [Save tests](../NightshiftLab/tests/store.test.luau) isolate generations and block replay of interrupted payments. [Wallet tests](../NightshiftLab/tests/wallet.test.luau) check the cash balance independently of HUD refresh. |
| Known issue | Looping grip → walking interrupted | The [specification](../NightshiftLab/SPEC.md#acceptance-checks) records this on 1.0.2.1. Keep the gesture short and retest immediate movement after taking supplies. |
| Known issue | Collectible display props → duplicate loot | The [prior live finding](../NightshiftLab/SPEC.md#acceptance-checks) explains why a display cannot serve as a stock counter. [Prop tests](../NightshiftLab/tests/props.test.luau) cover repeated scene updates after collection. |
| Unverified | Story-mode Fence → inventory and wallet | Check the actual offer, item removal and cash change separately, then save and reload. The [trade layer](../NightshiftLab/scripts/lib/ns_trade.luau) rejects custom sales. |

## Add evidence

1. Choose one observable claim per row. Name the producer, consumer, target versions and source revision, including relevant local edits. Link to the owning code and the smallest reproducible test or checklist.
2. Record the command or scenario, expected signal, result and remaining gap. For a live observation include the profile, duration and evidence type. Keep offline checks when adding a live result.
3. Keep raw logs, coordinates, saves, screenshots, machine paths and generated artifacts private. Share a sanitized summary. When a build changes, retain the old scope until the check has been repeated.
