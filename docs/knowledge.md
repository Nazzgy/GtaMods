# Development evidence

Use [Graphify for source relationships and REA when needed](analysis.md). Record the checkout revision and its local changes. For artifact-specific claims include a digest and the observed build identity.

Use this register to find an existing implementation, its tests and the limit of each result. The shared target is Windows x64, offline story mode, GTA VI 1.0.2.1, VODKA 0.8.1 and VISE 0.9.5. [Nightshift Lab](../mods/NightshiftLab/README.md) pairs its 0.4.5 entry script with Nightshift Pocket 0.4.1. The [specification](../mods/NightshiftLab/SPEC.md) defines gameplay acceptance.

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

### InteriorObjRemove runtime split

**Verified offline on local changes to `464ba58`.** [InteriorObjRemove](../mods/InteriorObjRemove/README.md) owns the removal entry, library and collision tests. The default entry starts with an empty selection and leaves the world untouched on load and reload. Kamovice generates `scripts/InteriorObjRemove.luau` for a selected project and includes `scripts/lib/interior_obj_remove.luau`. The saved room format is unchanged.

Discovery found eight projects. The independent InteriorObjRemove and Motion builds and their extracted ZIPs passed 41 and three tests respectively. The ZIP inventories have no common members. The 32 Kamovice checks included staging the three live scripts and one interior library from their separate owners. The shared platform passed 59 checks.

The offline VISE host ran the shop selection for slot 76 using the renamed import from the editor source and the library from the standalone ZIP. Simulated responses confirmed one hide, at least 15 line tests and one restoration on leaving the room. No live physics test was repeated and no game or profile was modified during this split.

### Kamovice Preview 3.3 installer

**Verified offline on local changes to `140a453`.** The previous folder selector returned an existing empty Kamovice directory as its destination. The installation check then rejected it as an unrecognized update. A probe against the Preview 3.2 selection methods reproduced this decision. The exact cause of the reported failure on an existing installation was not established.

The [Inno Setup wizard](../apps/Kamovice/setup/Kamovice.iss) built with the pinned 7.1.1 compiler had SHA-256 `a1c91cb0832083d65410e58a867412abeea1b8b98c07b4ce6d8153fbeb7afc5a`. Only the instructions changed among the 3,673 packaged files compared with Preview 3.2. The installer uses the [support helper](../apps/Kamovice/setup/Setup.cs) for folder checks, payload verification, backups and recovery.

| Check | Result and limit |
| --- | --- |
| Full installer | Silent, unregistered installs into a pre-created empty Kamovice directory and through the Studio subfolder of an extracted Preview 3.2 matched all 3,673 files. Seven extra files survived and the backup matched the original tree. The upgraded app passed `--test` and `--library`. |
| [Windows tests](../apps/Kamovice/setup/test_setup.py) | All 32 Kamovice setup tests passed. A synthetic installation with shell links redirected into the fixture and Windows registration disabled exercised shortcut creation, repair and uninstall while preserving personal data. Tests also covered running copies, damaged payloads, conflicting paths and restoration from backup. No manual wizard interaction, real Windows app registration or gameplay was tested. |

### Kamovice Preview 3.2 installer

**Verified offline on local changes to `d1b34ab`.** The first package check identified build-directory paths in the Rust readers. Remapping the external build directory as well as the home directory fixed the build without changing the package checks. The installer SHA-256 was `ed4219d53a9cd60dca4e819799c7e99574c063a49cb9aafb940720543a9eccbb`. The packaged desktop executable had SHA-256 `0525c26884b955c4f0819d20c5bdd4caf03340899cae4bc8823ad5fe791714dc`.

The packager verified all 3,673 extracted files and the embedded VFS. Compared with the published Preview 3.1 package, only the instructions, six binaries and the clip table changed. The table contained the same clip IDs and row contents in a different order. Disposable upgrades from Preview 3.1 and from Preview 2 with a damaged executable preserved seven additional files and a complete backup of each original installation. No existing installation was upgraded.

### Kamovice desktop component boundaries

**Verified offline on local changes to `d1b34ab`.** [Studio](../apps/Kamovice/desktop/Studio.cs) composes the desktop in one place. The [component tests](../apps/Kamovice/setup/test_components.py) compiled animation, wardrobe, world, live monitoring and settings separately without the coordinator or sibling controllers. A separate library probe held the models file open, confirmed that neither list was published after the failed read, then released the file and obtained both read-only lists in a single notification. All 25 setup tests and 245 tooling tests passed.

The final desktop executable built with the reused library had SHA-256 `529381aa643c8960f566e83517501a494ddca14b06a58ed1d92f1f3de4918993`. Both TSV catalogs and the custom movement file matched the earlier index-based build. The built-in checks passed for navigation, shared loading, duo and trio playback, sequence mixing and the reference wardrobe. The [page lifecycle check](../apps/Kamovice/desktop/DesktopChecks.cs) covered a persistent page, a transient page, reactivation and a repeated return home.

In a disposable copy with the matching existing Atlas DLL, the off-screen check acknowledged a camera move and the interior panel opening and closing. The check did not assess the rendered image, live input or gameplay.

### Kamovice desktop layout and shared catalog

**Verified offline on local changes to `d1b34ab`.** The [desktop build](../apps/Kamovice/README.md#source-layout) compiled the WPF application and four Rust readers. The [catalog tests](../apps/Kamovice/setup/test_catalog.py) ran the headless build without artwork. All 23 setup tests passed, including incomplete input, duplicate IDs, cancellation of a waiting reader and cleanup.

| Check | Result and limit |
| --- | --- |
| Catalog generation | An initial build read the local archives. Its model table differed from the previous archive build only in line endings. After restoring CRLF for models, a rebuild using the saved indexes and the six raw clip fields reproduced both previous files byte for byte. The model table had 265,791 rows and the clip table had 294,838. |
| Desktop | The index-based build of `Kamovice.exe` had SHA-256 `c95d87cdb50e2d3123f5853680495e88f26d695fb823af1cd08dc76251499528`. The library, UI, duo and mix checks passed with empty optional catalogs. The library check exercised shared loading, search during startup and reuse of the wardrobe index. |
| Optional components | With the reference wardrobe and an existing matching Atlas DLL in a disposable copy, the parts check built nine cards. The off-screen Atlas check acknowledged a camera move and opening and closing the interior panel. These checks cover state and data. Visual quality and live gameplay were outside the test. |

### Kamovice and Motion directory split

**Verified offline on local changes to `c08edd9`.** The [desktop application](../apps/Kamovice/README.md) moved to `apps/Kamovice`. At that revision the [Motion integration](../mods/Motion/README.md) owned all four Luau files. No installed paths changed.

| Check | Result and limit |
| --- | --- |
| Mod discovery and packaging | Discovery returned the same seven mods. All 43 Motion tests passed before and after the move, including on extraction. The VISE ZIP was byte-identical with SHA-256 `3e10a6c6ad728626491fe9ccee35cfc3de3429de177f1135c1adcd6c8096c19c`. |
| Desktop and installer | Rebuilt the desktop, readers and Atlas DLL using the pinned sources. The five desktop checks and 19 installer and setup tests passed. The local installer SHA-256 was `9095deba41c5e658359db87e96a0228fb4a3a0c17306561fb72e3967aef152d4`. Its 3,673 paths matched Preview 3.1. Only the six rebuilt binaries and the instructions differed. An update of a disposable copy preserved four extra files and a complete backup. |
| [Interior checks](../apps/Kamovice/README.md#offline-checks) | The extracted application acknowledged a camera move and opening and closing the panel. Previously compiled test binaries from matching Atlas sources passed 11 room tests and three archive tests with the rebuilt reader and packaged library. No game session was started. |

### Kamovice Preview 3.1 installer

**Verified offline on local changes to `e3470b9`.** The [installer](../apps/Kamovice/setup/Setup.cs) had SHA-256 `c2e9bdf8650f2ad429f26ce3edd29eb93b7601af08c4c2fe77b31c8b893ad6be`. The extracted payload matched Preview 3 except for `Navod.txt`. The desktop application, DLL, catalogs and VISE scripts did not change.

| Check | Result and limit |
| --- | --- |
| Published Preview 2 and Preview 3 payloads | Updated disposable copies through the parent and installation folders. Repeated the update through Studio after removing the reader and damaging the DLL in a test copy. All three runs matched the 3,673 packaged files, preserved seven extra files and retained byte-identical backups of the previous trees. |
| [Windows regression tests](../apps/Kamovice/setup/test_setup.py) | Synthetic payloads covered clean extraction, repeated updates, a renamed installation, a running copy, foreign or damaged input, conflicting paths and failure of the final directory move. The noninteractive tests exercise the shared installer logic. They do not operate the folder picker or launch a game. |

### Atlas test repairs after Kamovice integration

**Verified offline on local changes to `523ac62`** with the pinned Atlas source and VISE 0.9.5. The [test procedure](../apps/Kamovice/README.md#atlas-test-binaries) keeps the guest compiler separate from the desktop build. The local installer SHA-256 was `d1d5b7e12454d05dd75ea78019b1895155ae467c650bbae2bc438ff3001089f7`.

| Check | Result and limit |
| --- | --- |
| Original 24 failures | Providing Cargo and rustc from nightly-2026-10-08 with the WASM standard library resolved 12 on the original code. After repairs to diagnostics, dialogs, module structure, theme colors and the menu test selector, all 24 passed directly. The menu check still measures the original gaps. |
| Library | Rust reported 1,457 passed, zero failed and 11 ignored. This includes a new dialog test. Some upstream tests return success after reporting missing optional fixtures. The result is not proof of coverage of every private asset. |
| Additional runs | All 11 ignored cases were requested separately. Two GTA VI rendering tests and one plugin overlay test ran successfully on a device. Three other device cases returned early for lack of the GTA V Legacy pack. The line-count report and 20,000-entity map benchmark ran successfully. Benchmark timing is not gameplay performance. |
| Archive tests | Eleven room tests passed including the real project producer. The panel test passed. Both collision round trips failed with an older development reader and passed with the integrated Studio reader. All three export layouts retained the previously verified VFS digest. |
| Packaged desktop | The installer verified 3,673 files and the embedded VFS. The extracted build passed `--atlas-check`, `--test` and `--library`. No gameplay or manual dialog interaction was tested. |

### Kamovice and Motion integration

**Verified offline on the local merge of `7a161d5` and `4af4d69` with integration fixes.** The [desktop checks](../apps/Kamovice/README.md#offline-checks) used GTA VI 1.0.2.1 archives and the pinned Atlas and reader revisions. The local installer SHA-256 was `f69a9e955fe15c5bedadc8279938926596d9166ca94d4ecbe33fe84d84037447`. This was a local build. The published Preview 2 predates the merge.

| Check | Result and limit |
| --- | --- |
| [Installer](../apps/Kamovice/setup/build.py) | All 3,673 extracted files matched the packaged inventory and hashes. The six packaging guards passed. The full catalog passed `--test`, `--library`, `--duo-test`, `--mix-test` and `--parts`. The first two also passed with empty optional catalogs and no Atlas DLL. |
| [Viewer](../apps/Kamovice/desktop/World/Atlas.cs) | `--atlas-check` received a camera acknowledgement followed by the native interior panel opening and closing. The archive index contained 932 shaders, 2,821 particle effects and 351 distinct PNG previews. This checks data and panel state without judging visual quality. |
| [Editor](../apps/Kamovice/interiors/rooms_ui.rs) | Eleven world tests and sixteen viewer tests passed, including a real project, picking, undo/redo, shortcut routing, world manipulation, time and weather, and both collision round trips. Script-only, stock-name and private exports all contained the same tested VFS digest recorded below. No gameplay or walkability check was performed. |
| [Scripts](../mods/Motion/tests/Motion.test.luau) | All 43 VISE 0.9.5 tests passed on the stage and extracted add-on. F6 controls the camera and F8 controls pose capture with Ctrl and Shift held. The host cannot supply a real mission flag. Three separate simulations with substitute mission and projection data covered selection, camera cycling and release. |
| Standalone Atlas | Of 52 failing upstream checks on an intermediate build, 24 also failed on the previous editor. All 28 differences passed on the corrected build. A broader parallel run missed the initial synthetic pick before testing Delete. Ten single-threaded and ten parallel repetitions of the ten world control checks passed on both versions. The final two-thread suite passed 1,432 tests with 11 ignored. Its 24 failures matched the previous editor’s failure list from the comparison. The upstream suite remains red. |

### Motion 1.5.1 bundled VFS

**Verified offline on local changes to `8e38cd6`.** The [Motion build](../apps/Kamovice/setup/motion_vfs.py) extracted the pinned VISE 0.9.7 revision `55d46f99`, applied the local patch and passed 979 VFS checks. Its executable code section matched the previously tested plugin. The distributed editor embeds the exact live-tested plugin with SHA-256 `95ab24a728a3af62b4f796f80d9674dc01cd8b40f5e140436b9d3705e46bc1f1`. Rebuilding with a different compiler or linker can change the binary digest.

The three packaging guard tests and 13 desktop checks passed. Private, stock-name and script-only exports each contained one plugin, a versioned MIT notice and no INI files. For the six-shop case, the exported scripts, plugin and collision file matched the prior in-game test byte for byte. Extracting the installer preserved the verified editor DLL. These are packaging checks. The gameplay observations below are from the earlier live session.

### Motion 1.5.0 per-placement interior collision

Verified with local changes on `8e38cd6`, VODKA 0.8.1 and VISE 0.9.7 with the per-placement VFS extension. The [editor](../apps/Kamovice/interiors/instance.rs) reads the original model and placement from the installed map. The exported add-on contains a single private bounds resource plus the script and library. The VFS extension selects its source slot when constructing the primary bounds of a matching live interior proxy.

| Status | Check | Result and limit |
| --- | --- | --- |
| Verified offline | Real shop project | Opening the saved selection preserved slot 76. The six map records yielded distinct names. The edited geometry kept 23 of 24 primitives. A decoded comparison with an independently edited reference passed. No shared stock-name file was exported. |
| Observed live | Baseline | Registration of the first prototype was too early. The guard left the stock map active. Two scans of 18 probes at seven stops all hit the table. The later private-map experiment still returned the stock interior and obstacle despite registration. That approach was discarded. |
| Observed live | Final export | One runner and shader cache, all six locations and a return to the first. Each visit used 15 vertical and three horizontal probes twice. All 72 target probes cleared, all 180 control probes hit the original shape and no result was invalid. Seven fixed-camera frames showed the display table missing only at the chosen location. |
| Observed live | Controls | At both target visits a separate vertical probe reached the floor instead of the 0.803 m table top. Floor, counter, mannequin base and adjacent wooden table controls retained their heights throughout. Separate cap props remained suspended. The test measured contact lines and rendered views, without a player walk through the display. |

An intermediate mixed-object VFS build crashed before gameplay. A full rebuild resolved that startup failure. The final session closed with exit code zero and unchanged original files. The temporary navigation probe was disabled after the test. The scope is a matched box in a named shared interior. Some other collision types have no verified independent shape.

### Motion shared interior feasibility

**Verified offline on local changes to `8e38cd6`.** Six surveyed map placements use `INT_CLT_3_GFA`. Shop table 76 is one of 184 base entities and belongs to none of the seven optional entity sets. In a separate in-memory experiment the map reader accepted a new archetype reference for one placement, leaving the other five maps identical. Re-reading the trial type data confirmed the new archetype identity and physics dictionary, with the other 120 archetypes unchanged. In a separate working buffer the bounds writer removed box 11 from child 2. That geometry retained 23 of 24 primitives and passed comparison with an independently edited reference. The original still contained all 24.

**Earlier offline experiment.** VISE 0.9.5 at `5f086708` treats map and static bounds resources as mount-only in `plugins/vise-vfs/src/stream_index.hpp`. Its add-on registration path excludes these types. The experiment did not register a new resource or exercise streaming. Motion 1.5.0 supersedes this approach by selecting a private source at interior construction time.

### Motion 1.4.0 interior placement and collision checks

Local changes on `8e38cd6`. The [exporter](../apps/Kamovice/interiors/motion_rooms.rs) checks every same-model placement in the building before choosing a hide sphere or a retry point. The [runtime](../mods/InteriorObjRemove/scripts/lib/interior_obj_remove.luau) uses volume centres for activation, preserves the original pivot for ownership and rechecks failed attempts while the object is visible. The [collision scan](../apps/Kamovice/interiors/room_collision.rs) can read named instanced bounds without offering an override. In the local survey, 916 of 2,115 named placements used instanced resources. A directory labelled unique can still have multiple placements.

| Status | Check | Result and limit |
| --- | --- | --- |
| Verified offline | 16 interior definitions | Single-slot geometry checks covered 12,177 drawable children. Of 857 otherwise eligible placements with another origin of the same model within 0.201 m, 671 passed the new individual point and radius checks. The remaining 186 were too close or lacked a safe point. This excludes further restrictions from shared collision files and checks between multiple selections. |
| Verified offline | Runtime and editor | Four failures reproduced with the earlier runtime covered a stale model, unloaded collision during a retry, an invalid ray and a distant pivot. All 39 Motion checks passed at 20, 30, 60, 120 and 240 Hz and the extracted ZIP passed. The platform passed 59 checks. Atlas passed 41 world checks, the archive round trip and ten editor checks. The airport test still removed 22 primitives and retained all 403 triangles. |
| Observed live | First three-building pass | The script accepted 15 of 18 attempts. The motel chair touched the desk and tray seam. A nightstand's probe hit a 25 mm high detail of the retained structure. The shop coffee table overlapped the stock box of an unselected display table. The guard restored the three affected props. |
| Observed live | Same placements after correction | The gym, motel and clothing shop reported 7/7, 6/6 and 5/5 accepted hides with zero pending restores. Two jacket origins were about 18.4 cm apart. The fixed shop display table remained solid. Exporting that table itself was refused because its bounds are shared across locations. |
| Observed live | Separate collision probes | 54 rays per slot in each state gave 2,916 completed tests and zero invalid results. The gym, motel and shop recorded 266, 219 and 143 target hits before editing, zero while edited, then the original counts after restoration. The mannequin proxy had no attributable hit in any state. Only 17 of the 18 slots had independently measurable starting collision. |
| Observed live | ID19 regression, same project | 250 accepted hides, zero blocked and zero pending restores. All 250 slots received 54 additional rays in each of three states, 40,500 completed probes in total. The original, edited and restored counts for the selected models at their placements were 10,681, zero and 10,727. Slot 1271 only registered on restoration. All 44 previously blocked slots registered before and after, with 1,477 hits on each control pass and zero while edited. |
| Observed live | ID19 movement | The player stopped at local positions 2.760 m, 6.773 m and 2.760 m along the same route. The edited stacks cleared to the floor. The retained staircase still stopped the player. |

Both passes used the same isolated runner, save directory and shader cache with VFS overrides disabled. Each session closed normally with unchanged originals. The private probe requested temporary NPC and police ignore. Fixed views showed that objects on top of furniture are separate placements. Removing the nightstand left a lamp and a small item suspended. Retained surfaces and other visible props can still block a path. Sampled lines cannot establish complete clearance for every layout.

### Motion 1.3.1 warehouse prop collisions

Local changes on `8e38cd6`. The ID19 warehouse test used VISE 0.9.5 in offline story mode, one existing isolated runner, its save directory and shader cache. The test reloaded the export for the original 250 slots without a replacement bounds file. A diagnostic replay of the 1.3.0 guard identified the first contact for each of the 44 blocked slots. Thirty were other selected props, four were other visible fixtures, eight were retained building surfaces and two were the target itself. Retrying while the target was visible could also block the retry on its own collider.

The [new runtime](../mods/InteriorObjRemove/scripts/lib/interior_obj_remove.luau) separates the exact target from visible neighbours, repeats obstructed lines and uses the [exported geometry](../apps/Kamovice/interiors/room_collision.rs) to check retained floors, walls, steps and rails. A hit on an unrecognised surface still rejects the removal. The model's original collider must pass the post-hide test.

| Status | Check | Result and limit |
| --- | --- | --- |
| Verified offline | Export and guard | 29 Motion tests passed at 20, 30, 60, 120 and 240 Hz and the extracted ZIP passed. The platform passed 59 checks. Atlas passed 37 world checks plus the archive test and seven embedded editor checks. |
| Observed live | Final ID19 run | The script reported 250 accepted hides, no blocked slots and no pending restores. Fixed views showed the main stacks, rear shelving and side racks before and after the edit. The stairs, columns, floor and unselected pallets remained. |
| Observed live | Independent measurements | Each of the 44 previously rejected slots received 54 additional rays per state, 7,128 in total. Matching the original model and placement within 0.16 m gave 1,441 hits on 43 slots before, zero on all 44 while edited and 1,477 on all 44 after restoration. Shelf 1100 had no attributable hit until restoration. No probe failed. These counts exclude hits on other objects and the building. |
| Observed live | Walk and controls | Local stopping positions were 2.760 m, 6.773 m and 2.760 m from the same lane origin. During the edited walk all nine cargo points reached the floor in three scans. Seven of nine horizontal paths cleared and two hit the retained stairs. Two original control rays hit another model during the last stock scan. The edited reference heights matched the initial stock scan. |

Earlier runs with manual intervention or position drift are excluded from the walk result. In the final session the private probe requested temporary NPC and police ignore before positioning the player. It left entity and world collision enabled for the walk. These test-only calls are absent from the shipped mod. The runner closed normally with unchanged original files. The observations establish the sampled placements and route in this scene. They do not prove continuous clearance for every possible layout.

### Motion 1.3.0 collision checks

Local changes on `8e38cd6`. The [Motion runtime](../mods/InteriorObjRemove/scripts/lib/interior_obj_remove.luau) uses placement-specific oriented volumes and checks both collision readiness and native results. The [export checklist](../apps/Kamovice/README.md#collision-and-restoration) describes the sampling limits. Live tests reused the existing isolated runner, its data directory and shader cache. Neither test replaced the normal installation. A test script positioned the player before each walk, then used movement controls.

| Status | Check | Result and limit |
| --- | --- | --- |
| Verified offline | VISE 0.9.5 | All 18 Motion tests passed at 20, 30, 60, 120 and 240 Hz. Tests cover invalid rays, missing outputs, ignored setters, late collisions, loss of readiness and visible retries. The extracted ZIP and 59 platform checks passed. |
| Verified offline | Desktop | 36 world tests and the separate local archive test passed. Five embedded editor checks passed, including the two-volume reception group and its 22 removed collision shapes. |
| Observed live | Reception without the replacement | The counter entry was active with stream overrides disabled. A contact at Z 3.925 m rejected slot 9. The renderer showed the counter, probes detected the original obstacle and the walk stopped at local Y 7.155 m. |
| Observed live | Reception with the replacement | A first check restored the counter during streaming even though the walking route later cleared. Retrying while visible allowed a new hide only after the volume cleared. In the combined test VFS intercepted the matching replacement. The script reported 38 accepted hides and one blocked fax out of 39. The counter disappeared, all four horizontal probes cleared and the player walked from local Y 5.900 to 9.455 m. The fax, branding and light strip remained visible. |
| Observed live | ID19 warehouse, combined session | The selection of 250 yielded 206 accepted hides, 44 blocked slots and zero pending restores. One additional shelf was restored during a later check. All nine vertical cargo probes reached the floor in all three edited scans. Seven of nine horizontal paths cleared and the retained stair structure blocked the other two. Walking stopped at 2.761 m before, 6.773 m after and 2.760 m on restoration. The first and last ray results matched. The comparison covered 198 samples across three passes in one session, with normal shutdown, exit code zero and unchanged original files. |

The counters report script state. A blocked contact may belong to a neighbour. Checks sample oriented volumes and repeat over time, so thin geometry between samples and brief streaming transitions remain possible. No blanket change to building or player collision was used.

### Motion 1.2.1 warehouse ID19

Observed live on local changes to `8e38cd6`, GTA VI 1.0.2.1, VODKA 0.8.1 and VISE 0.9.5. All three passes used one game process, the same isolated runner, save directory and shader cache. The test positioned the player before each pass. Each measured walk used movement controls only. The VISE entry changed from an empty selection to the [Motion export](../apps/Kamovice/README.md#remove-an-interior-prop) and back by script reload. Stream overrides remained disabled.

The `ID19_WHS_1_GF` definition yielded 1,310 drawable placements. Room 1 held 453. The project selected 250 props including pallet loads, cartons, shelving and trolleys. Reopening the project and undoing and redoing the selection passed offline. The editor found no separate static boxes to export for these props.

| Selection | Measured walk from 0.900 m along the lane | Probes and renderer captures |
| --- | --- | --- |
| Original | Stopped at 2.760 m | Nine elevated hits across three rows of cargo. All nine horizontal paths were blocked. |
| 250 props removed | Stopped at 6.773 m, 4.013 m farther | All nine former cargo points reached the floor at Z 2.5750 m. Seven horizontal paths cleared. The other two hit the building near the stairs at 7.085 m, consistent with retained triangles at 7.086 m. The visible stacks and shelving disappeared. |
| Original restored | Stopped at 2.760 m | The stacks returned, all nine elevated hits reproduced and all nine horizontal paths were blocked again. |

Three scans per pass agreed. Four reference heights, including a raised surface near the stairs, stayed unchanged. The runner closed normally with exit code zero and the original files unchanged. This establishes the sampled aisle and camera views. The test did not inspect every one of the 250 props individually or exercise the desktop mouse controls.

### Motion 1.2.1 airport reception

Local changes on `8e38cd6`. Offline story mode, GTA VI 1.0.2.1, VODKA 0.8.1 and VISE 0.9.5. The test used the editor's export code and a private copy of a story save. A script ended the opening idle task and positioned the player before the trial. A fixed camera recorded the comparison. The measured walk used forward and lateral controls with steering and no position writes. Two earlier attempts stayed in the opening pose and do not count as room tests. The first stock log exceeded the per-tick message limit after its measurements. The final control repeated the trial with buffered logging.

| Status | Selection | Result and limit |
| --- | --- | --- |
| Observed live | Stock and 1.2.0 | At the airport reception the stock counter stopped the player at local Y 7.155 m. The two-box replacement mounted, yet the counter remained visible and stopped the player at 7.156 m. A test hide on the counter itself removed the visible mesh while the independent collision remained. |
| Verified offline | Corrected export | The coarse group and 20 additional panels across two shared geometries accounted for 22 of 467 primitives. The original 403 triangles were retained. A point on the matched coarse geometry now drives the hide. Object identity still uses the original pivot. |
| Observed live | Counter alone | VFS reported the matching type 6 mount. The counter disappeared. Horizontal probes at 0.36 and 0.74 m crossed the front. A computer then obstructed the walk. The lateral probe identified a separate refrigerator. Neither was part of the selected mesh. |
| Observed live | Counter and 38 individually selected props | With the same collision file, the player crossed the former counter from local Y 5.900 to 9.474 m in 2.91 s, deviating by at most 0.10 m laterally in the sampled walk. Three passes found the same 3.4001 m floor at seven counter points and four controls. All four horizontal probes were clear. The separate logo and light strip remained visible. |
| Observed live | Empty selection and stream overrides disabled after restart | The counter returned on screen, both horizontal paths were obstructed again and the player stopped at local Y 7.155 m. The last three trials reused the same runner, data directory and shader cache. |

These observations cover the tested interior and selections only. They do not establish that the editor can classify arbitrary shared meshes, that every neighbouring prop must be removed, or that a user click in the desktop viewport works in every scene.

### Motion 1.2.0 interior collision

Local changes on `8e38cd6`. [Collision export and restoration](../apps/Kamovice/README.md#collision-and-restoration) target VISE 0.9.5 and GTA VI 1.0.2.1.

| Status | Check | Result and limit |
| --- | --- | --- |
| Verified offline | Object collision | Eight Motion tests passed across 11 simulated tick rates between 20 and 240 Hz and the packaged ZIP passed its retest. Mocks exercise identity checks, pre-disabled collision, protected and replaced handles, late streaming, cleanup, retry and the restart-only mode. |
| Verified offline | Static bounds | Of 223 placements in the sample airport interior, the geometry checks proposed one reception desk at slot 9. Two boxes formed a dedicated group. Its local extents matched the bespoke model within 5 mm at the building pivot. This is a geometric inference, independent of the model's rotation. The VFS replacement decoded with 465 of 467 primitives, all 403 triangles, remaining materials, transforms and flags intact. Undo produced no replacement. Redo reproduced its bytes. |
| Verified offline | Desktop | The editor and startup checks, the ambiguous and structural shape checks, the archive round trip and the Studio self-test passed. The installer extracted 1,008 matching Studio files. |
| Unverified | In game | No proof of the VFS mount, the two boxes' ownership, player access or interaction prompts. Bounds can be shared. No general removal of triangle meshes, ambiguous collisions or repeated templates. Never use a preview or a count of removed shapes as evidence that the route is clear. |

### Motion 1.1.0 interior editing

Local changes on `8e38cd6`. The [editor and its archive checks](../apps/Kamovice/README.md#remove-an-interior-prop) target the Xbox 1.0.2.1 data and [VISE 0.9.5](https://github.com/letilav0/VISE/releases/tag/v0.9.5). Earlier observations retain their recorded versions.

| Status | Check | Result and limit |
| --- | --- | --- |
| Verified offline | Atlas world selection | An interior supplied 223 drawable placements. A ray hit the chosen child's triangles with only that model marked ready for picking. With simulated GPU readiness, the streamer's selected instances contained the target once before removal, zero times after removal and once after restoration. Project reload reproduced the script. Tests also cover stale transforms, same-model siblings, invalid batches and undo history. |
| Verified offline | Studio and installer | Embedded startup state and headless panel Delete, undo and redo passed. The desktop test, library, duo and mix commands passed. Extracted installer files matched all 1,008 Studio inputs including the interior library and 993 tiles. |
| Verified offline | VISE SDK and runner | Verified both distributions. Motion passed five tests at 30, 60 and 120 Hz and the extracted ZIP retest. One exported entry dispatched a model hide and matching restore in the mock host. The platform passed 59 checks and Nightshift passed 109 plus CTest. |
| Unverified | Interactive and gameplay results | The checks do not establish rendered pixels or mouse focus. No live verification of model matching, collision, room access, overlap with other scripts or restoration after unloading. A visibility change alone does not establish a clear floor for Nightshift equipment. |

### Handcuffs approach and vehicle controls

| Status | Check | Result and limit |
| --- | --- | --- |
| Observed live | Handcuffs 1.1.0 at `2a8627c`, VISE 0.9.1 | One session logged standing approach timeouts, repeated hatch timeouts and two failed walks to the right rear seat. Local passenger coordinates barely changed on repeated legs. The player reported loss of aim and interaction. The old cargo loop explicitly disabled both controls. The log does not identify a physical obstacle. |
| Verified offline | Local 1.1.1 changes on `2a8627c` · [approach](../mods/Handcuffs/tests/approach.test.luau), [obstruction](../mods/Handcuffs/tests/obstruction.test.luau), [boarding](../mods/Handcuffs/tests/boarding.test.luau) | The simulated host exercised a stalled close arrest, blocked sight, a cancellable trunk walk without input suppression and a single entry request at the observed rear passenger position. Cancellation and an occupied seat released the hinge. Actual navigation, animation alignment, input and successful seating or trunk loading still need a game session. |
| Observed live | Local Handcuffs 1.1.1 on `2a8627c`, VISE 0.9.1 | Three hatch approaches stopped 0.38, 1.64 and 1.66 m from the walking target before the turn. The first gap exceeded the 0.32 m entry threshold. Two subsequent attempts with different cargo dimensions logged attachment inside the cargo area. The log does not identify a collision or establish how the animation looked. |
| Verified offline | Local 1.1.2 on `2a8627c` · [hatch regression](../mods/Handcuffs/tests/hatch.test.luau) | With simulated coordinates, 1.1.1 never requested a turn at the centred 0.38 m gap. The fix requested a side step from 1.64 m away, returned to the target, rejected a lateral 0.38 m gap and began climbing from a settled, centred stance. The host checks task and attachment requests. Live pathfinding and animation completion remain unverified. |
| Observed live | Local Handcuffs 1.1.1 on `2a8627c` | A player reported a driver returning to a car after T and an interrupted arrest. The session recorded standing arrests by cars followed by `target lost`. It also recorded `Trunk visible` and `lost NPC` after driving. The old log identifies neither the exact failed eligibility check nor whether a passenger died or became unavailable. |
| Verified offline | Local 1.1.3 on `2a8627c` · [driver](../mods/Handcuffs/tests/driver.test.luau), [cargo death](../mods/Handcuffs/tests/cargo_death.test.luau), [retention](../mods/Handcuffs/tests/retention.test.luau) | The simulated host reproduced cancellation on queued re-entry and detachment on death before the fixes. Tests cover a retry without re-aiming, seated driver protection, an interrupted attachment, closed and open lid handling, explicit unloading, ownership checks and transient or sustained handle loss. Actual engine retention, crash physics and driver behaviour still need live verification. |
| Verified offline | Local Handcuffs 1.1.3 with Motion 1.0.0 | The extracted Handcuffs ZIP passed 12 tests. A separate simulation with Handcuffs, the window controls and both Motion scripts passed 13 tests at each of 30, 60 and 120 ticks per second. It omitted the optional loadout and spawn scripts. The cargo test resets the host's 64-call history between the climb and the simulated impact. |

### NPC knockout, carry and vehicle entry

[Abduction Mod #3, stage 1](https://github.com/Nazzgy/GtaMods/issues/3) · GtaMods `d3eaec8`, GTA VI Xbox Series 1.0.2.1 (`xboxsx-930`), VISE 0.9.1. The [live trial](#carrylab-in-the-authoring-profile) covers knockout, explicit wake-up and carrying. The [vehicle trials](#carrylab-vehicle-interactions) confirm a trunk handoff. The rear-seat handoff remains open.

| Status | Check | Result and limit |
| --- | --- | --- |
| Verified offline | [VISE profile][npc-profile] → local x64 image | SHA-256 `e95020b2fa4a721db3df59fdecf75621730ac559d8835252f6c3b658d5a08993`, image size and PE timestamp matched. At each [catalog][npc-natives] RVA, the function bounded by the PE exception table contained its native ID for `TASK_KNOCKED_OUT`, `TASK_CARRIABLE` and `TASK_ENTER_VEHICLE`. This checks identity only. |
| Source only | [Unarmed KO pairs][npc-melee] → recovery | In `gameplay@melee@unarmed@chr_jason@noncombat` and the corresponding `chr_lucia` dictionary, `takedown_front_d2_v1_ko_punch_att` and `_vic` have matching durations within each pair. The clips alone establish neither survival nor recovery. |
| Source only | [Injured character][npc-pairs] → carry | Under `gameplay@interaction_ped@carry@injured`, `pickup_body`, `carried` and `putdown_body@to_ground` each have matching `ped1` and `ped2` clips. Separate `carry@loco` dictionaries cover walking, turning and stopping. The [Nightshift gesture](../mods/NightshiftLab/scripts/lib/ns_motion.luau) handles a box. A human carry still needs two aligned actors and working controls. |
| Source only | [Sedan storage][npc-pairs] → [rear seat][npc-car] | `veh_storage@car@sedan` has paired `stow` and `remove` clips. Both standard rear seats have an `unconscious` clip under `normal@base` (8.433 s). Filtering `gameplay@vehicles@car@enter@` for `@rear_` found 348 clips in 83 dictionaries. None clearly identifies a carrier placing a passive passenger. Storage, entry and a seated pose are separate findings. |
| Source only | [Script index][npc-scripts] → candidate scenarios | Intersect the program rows containing all three task IDs above. Twenty of 746 match, including `motelgetpainkillers` and `bankheistprepcartelkidnap`. Counts give no actor or execution order. [Story scenes][npc-story] explicitly reference a trunk in `mtl_pain@ig13_into_trunk_igsc` and `ban_carte@ig11_remove_from_trunk`. They do not establish rear-seat placement. |

**Seat acceptance.** Observe both actors at a rear door and verify the same NPC occupies the intended seat. A forced seat assignment, a trunk interaction or a successful animation request cannot pass the rear-door check.

[npc-profile]: https://github.com/letilav0/VISE/blob/9fea479fcf67e9f4b1d04b67640e50acb59873b8/profiles/1.0.2.1.json
[npc-natives]: https://github.com/letilav0/VISE/blob/9fea479fcf67e9f4b1d04b67640e50acb59873b8/profiles/natives.1.0.2.1.json
[npc-melee]: https://github.com/ragetools/vi-data/blob/83e3ab27f58fd6afef54bd1ba0d0a09052468b33/clips/anim/ingame/gameplay/clip_melee.json
[npc-pairs]: https://github.com/ragetools/vi-data/blob/83e3ab27f58fd6afef54bd1ba0d0a09052468b33/clips/anim/ingame/gameplay/interaction_ped/clip_interaction_ped.json
[npc-car]: https://github.com/ragetools/vi-data/blob/83e3ab27f58fd6afef54bd1ba0d0a09052468b33/clips/anim/ingame/gameplay/vehicles/clip_car.json
[npc-scripts]: https://github.com/ragetools/vi-data/blob/83e3ab27f58fd6afef54bd1ba0d0a09052468b33/scripts.json
[npc-story]: https://github.com/ragetools/vi-data/blob/83e3ab27f58fd6afef54bd1ba0d0a09052468b33/clips/anim/ingame/scripted/clip_story.json

### CarryLab in the authoring profile

[Trial procedure](../mods/CarryLab/README.md) for [#3](https://github.com/Nazzgy/GtaMods/issues/3). Local changes on `d3eaec8`, GTA VI 1.0.2.1, VODKA 0.8.1, VISE 0.9.1, Series X, 2560×1440, hardware RT, RTX 4070 Ti SUPER, driver 621.40. Each trial used `launch authoring --scenario carry --title-a --frames --hud-dx12 --hold 110 --timeout 225 --close`. The trigger, actor placement and carry method changed during development. These are functional observations.

| Check | Observation | Limit |
| --- | --- | --- |
| Setup | The first scan found no eligible NPC. On the second run an ambient civilian stayed 22.7 units away. | Both sessions passed startup only. Later trials placed the selected civilian beside the player before measuring. |
| Knockout and wake | On the fourth run, the same subject fell, retained 10 HP and set `WAS_PED_KNOCKED_OUT`. The renderer showed **Pick Up** and **Loot**. After `_REMOVE_KNOCKED_OUT_STATE` the flag cleared, health read 75 and the subject stood up. | `IS_PED_INCAPACITATED` stayed false during KO. This was an explicit wake request. |
| Manual animation experiment | In trial three the original paired clips played with the NPC too low and the player stationary. Trial four corrected height and allowed movement by shortening the carrier's clip. | The hold looked unsupported and the NPC became mission-owned during release. The script stopped. This path was removed in favor of stock interaction. |
| First stock attempt | The fifth run recorded a second knockout and 3.09 units of player movement, with no carry link in 13 samples. **Pick Up** appeared after the player moved closer. | A Windows lock interrupted the result snapshot after the sequence. The test now retries a transient snapshot replacement and a fixture checks that a persistent failure still surfaces. |
| Stock pickup and walk | The sixth run added one approach step and held Y. The game lifted the same NPC without scripted attachment or paired playback. All 12 carry samples reported a link, with 2.68 units of travel and a 135° turn. | Y did not release the NPC. The **Drop** prompt showed Space, mapped to X on this setup. The check correctly failed. |
| Observed live · complete trial | Trial seven used X for **Drop**. One ambient civilian survived KO, stood after explicit wake-up, then remained knocked out during the second pickup. The game supplied the entire pickup, shoulder carry and put-down. All 12 carry samples confirmed the same linked passenger. Maximum displacement from the start of carrying was 1.78 world units and peak angular deviation was 177.2°. Renderer frames showed the approach, lift, movement, turn, stop and release. | This covers one complete trial with a prepared starting position. After release the NPC had 10 HP, remained knocked out and was no longer linked. Spontaneous recovery, a second wake after release and vehicle entry were not checked. |

All seven processes closed with exit code 0 and passed the original-file check. The final session ran for 190.8 s. The [script](../mods/CarryLab/scripts/CarryLab.luau) had SHA-256 `ed9602f795d097dfb97fb70605e1fcfa37a02890d68efd42894f65c3e728387a`. The [observer](../tools/local_carry.py) checks signals separately from visual review. The [scenario tests](../tools/tests/test_scenarios.py) include a negative case for walking without a subject.

### CarryLab vehicle interactions

Local changes on `d3eaec8`, GTA VI Xbox Series 1.0.2.1, VISE 0.9.1, VODKA 0.8.1. Same Series X, 2560×1440, hardware RT, RTX 4070 Ti SUPER and 621.40 driver as the ground trial. [Run each route separately](../mods/CarryLab/README.md#vehicle-trials) in the disposable authoring profile. The script prepared the NPC and a Vapid Stanier G2, then used the game's own controls for the handoff. No seat warp or scripted attachment was involved.

| Check | Observation | Limit |
| --- | --- | --- |
| Approach | The first attempt from behind the sedan dropped the NPC and put the player in the car. Two setup attempts missed the pickup or lost the returning subject. | A closer approach produced **Open**. The first open-trunk trial exposed **Clear & Stow Body**. Opening the lid alone left the NPC on the player's shoulder. |
| Observed live · trunk | After **Open**, tapping X selected **Clear & Stow Body**. The game switched cameras, animated the lift into the trunk and offered **Remove Body**. The same civilian stayed alive at 10 HP with KO set. In 26 consecutive samples both the parent and attachment checks matched the sedan and the seat check returned no occupant matching the NPC. | Only a stationary Stanier G2 was checked. This route can clear existing trunk contents. Use a disposable test vehicle. |
| Observed live · trunk cycle | The next successful stow used the same user interface. Y closed the loaded trunk, Y reopened it and X triggered **Remove Body**. The observer saw 22 samples in the trunk and 18 back on the carrier. The renderer showed both animations. | The NPC was still alive at the end of telemetry. The final frame showed a matching pedestrian walking away after sampling ended. The cause of release is unknown. |
| Observed live · right rear | The actor approached the right rear door, put down the NPC and entered the vehicle. The door opened. Across 60 vehicle samples the player appeared inside 21 times and the NPC occupied no seat. The renderer showed **Pick Up** again on the ground. | Applies to this position, model and input only. |
| Observed live · front passenger side | Holding Y beside the front passenger position dropped the same NPC outside and put the player in the car. None of the 59 samples placed that NPC on a seat. The final prompt offered pickup on the ground. | The sampled front-door angle stayed zero. The test establishes where both actors ended up. It does not establish how the door moved or rule out other scripted passenger interactions. |

Eight isolated sessions on the same initial save closed with exit code 0 and passed the original-file check. Two met their gameplay criteria, both using the trunk. The 198.3 s stow trial used script SHA-256 `2a460eec2ef122105b17721779b1b62019f3af7c60233f7d37e07c972921ac89`. The 213.1 s cycle and 200.0 s front test used `de1df50b9b95aff82381d2bb119900ee2962a6c637a69530e65955a17ea5f8f2`. These eight sessions covered stationary vehicles. See the [subsequent driving trials](#carrylab-closed-trunk-drive-and-recovery).

### CarryLab closed-trunk drive and recovery

[Driving procedure](../mods/CarryLab/README.md#closed-trunk-driving-trials) · [Roadmap #3](https://github.com/Nazzgy/GtaMods/issues/3). Three additional `authoring` sessions with local changes on `d3eaec8`, GTA VI 1.0.2.1, VISE 0.9.1, VODKA 0.8.1, Series X, 2560×1440, hardware RT, RTX 4070 Ti SUPER, driver 621.40. Each used the same initial save in a disposable copy. The script prepared one ambient civilian and one Stanier G2. The game handled pickup, stow, lid closure, driver entry and driving via `TASK_VEHICLE_DRIVE_WANDER`. No passenger warp, scripted attachment, escape task or lid command was issued during driving.

| Session | Observation | Interpretation |
| --- | --- | --- |
| Observed live · `trunk-drive`, 268.0 s | Over 67.3 s from first motion the sampled path covered 556.38 world units. KO stayed set, HP stayed at 10 and the same NPC remained attached. | No spontaneous recovery during this interval. This does not establish a permanent state. |
| Observed live · `drive-wake`, 266.4 s | Requested KO removal at 2.97 m/s. The next sample showed 75 HP and KO cleared at 0.37 m/s. The civilian remained inside for 61.5 s after recovery. | The original runner accepted the session. Replaying with the stricter [observer](../tools/local_carry.py) excludes it as a moving wake. |
| Observed live · `drive-wake`, 267.7 s | Three consecutive speeds exceeded 6 m/s. A single `PED::_REMOVE_KNOCKED_OUT_STATE` call at 9.34 m/s preceded a clear KO flag and HP rising from 10 to 75 at 9.14 m/s, 0.5 s later. All 112 subsequent samples including the first clear sample showed movement and the same occupant inside for 57.7 s. | No renewed KO, running, fleeing, lid opening or separation appeared during the observed interval. The sampled path from first motion covered 557.18 world units. |

The lid angle stayed at zero and the carry state stayed at 7 from first motion on all three drives. The renderer showed external views only. Internal attempts without a visible or measured signal remain unverified. A complete drive followed by retrieval and independent movement still needs a single uninterrupted trial.

All three sessions closed with exit code 0 and verified the original files unchanged. Script SHA-256 for the first two sessions was `5b86df140288200a28f4d5161a9e2466c860e4c1474035da0eb272426e1db392`. The final trial used `e2eb8de08507d6bc3170a08efff765c31cff639cda4dc93a14b9c562f621d596`. [Scenario tests](../tools/tests/test_scenarios.py) distinguish a requested wake from a measured change, movement from a stop, and detachment from a flee signal.

The separate scene checker passed on the first two sessions. On the third it failed the recorded startup frame (a loading fade at contrast 0.01375, below 0.02). The recorded result is unchanged. Six later frames from the drive and shutdown window were checked independently with the same contrast threshold. Their contrasts ranged from 0.135626 to 0.255600. NPC state inside the closed compartment comes from telemetry.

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

#### Supply runs in 0.4.5

The local changes on `e355fac` passed the native CTest and 109 Luau tests, repeated on the extracted ZIP for Luau. The new tests cover matching the active map destination before clearing it, timing each leg independently and refusing extra time on reboarding. A new player waypoint at the same coordinates cannot be distinguished from the mission waypoint.

The supervised checks used disposable development sessions, PhaseOnePad, the inventory probe, renderer captures and temporary scripts for walking, entering vehicles, AI driving and braking. The operator monitored the route, adjusted driving tasks and used the phone and station prompts. La Perle used continuous travel. The operator shortened part of the Port Gellhorn return trip and the later walk to the cooler with debug moves. Neither handoff used a teleport into the delivery zone, an inventory grant or a save edit. Elapsed times include stops for inspection and cannot establish the economic balance of these jobs.

| Check | Observation |
| --- | --- |
| Earlier 0.4.4 trial | Frame generation safe mode prevented the startup HUD check from passing. The game continued running. Death at the pickup and a later crash that destroyed the van both left kit stock at two. The route to VCIA remained active after vehicle loss. The child exited with code zero and the original files matched. |
| 0.4.5 startup and cancellation | With the disposable DX12 overlay enabled the readiness check passed. Calling Mia outside marked La Perle. A second call removed that waypoint and kept both kits. A third call started a new pickup. |
| La Perle | The vehicle marker appeared on the road by the stash house. Driving the marked Burrito changed the destination to VCIA. The on-road approach passed about 60 m from the shutter. A separate low-speed drive reached the marker in the yard. The 868 s receipt showed two Flux kits delivered and zero free slots. The probe went from 2/4 to 4/4 once. Leaving and re-entering the drop area kept 4/4. |
| Storage | Mia refused another job at 4/4. After an encounter with the resident, a stock collectible prompt temporarily took priority over the workbench. Once clear, Dani's upgrade deducted $900 in pocket cash and changed the storage level from zero to one with four kits retained. Mia then offered the Port Gellhorn run. |
| Port Gellhorn | The first Burrito drove to the second pickup. The objective switched to VCIA only after the player left it and boarded the marked second Burrito. On the way back a test script moved the stopped van and driver to the already surveyed approach, about 49 m short of the delivery point. The count was still 4/8 there. After driving the final stretch and stopping, the 952 s receipt showed four Nyx kits delivered and zero free slots. The count remained 8/8 on a second stop after reversing out of the zone. |
| First batch and persistence | A LabDebug move reached the cooler. A supervised workbench cycle reduced 8 kits to 7, recorded batch 1 and confirmed one carried brick. A manual save and reload in the disposable copy restored 7/8 kits at storage level one. Both the phone and the probe confirmed the count. The carried bag was absent after reload. The trunk was not checked in this session. |
| Shutdown | Both test children closed normally with exit code zero. The original settings, saves and storage matched the pre-launch hashes. The 0.4.5 check reported zero Nightshift tick errors. Both temporary development deployments were rolled back. |

Compare money immediately around each handoff. A separate bank balance change occurred near the starting car well before the first pickup. Its cause is unknown. Both balances were stable over both handoffs. The tests did not exercise a save during an active run, a shortfall that develops after dispatch, or the repaired loss route in traffic. The same waypoint cleanup was observed on cancellation and tested offline for vehicle loss.

#### Supply test coverage in 0.4.4

**Verified offline.** Local changes on `e355fac` passed the native CTest and 106 Luau cases, including all 106 on the extracted ZIP. The [supply tests](../mods/NightshiftLab/tests/supply.test.luau) use the actual store, trade and workbench logic with a simulated save and vehicle. They cover both loads, a first batch after reload, storage pressure, an interrupted stop, loss, cancellation and an interrupted booking. The [vehicle tests](../mods/NightshiftLab/tests/van.test.luau) simulate road probes, delayed creation, identity checks, driver changes and cleanup.

**Vehicle identity.** The [stash house records](https://github.com/ragetools/vi-data/blob/83e3ab27f58fd6afef54bd1ba0d0a09052468b33/locations.json) and [VISE POI catalog](https://github.com/letilav0/VISE/blob/v0.9.1/plugins/vise-menu/src/world_poi_catalog.hpp) identify search origins. They do not establish road access, nearby occupants or safe parking. [VISE vehicle creation](https://github.com/letilav0/VISE/blob/v0.9.1/docs/luau-cookbook.md) returns queue status without a vehicle handle. The [adapter](../mods/NightshiftLab/scripts/lib/ns_van.luau) infers the initial match from the previously clear spot, model, occupancy, position and heading. Test late arrivals after cancellation and complete the remaining [drive and reload checks](live-verification.md#collecting-the-remaining-evidence) before removing the cooler fallback.

#### Existing garage and inventory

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
