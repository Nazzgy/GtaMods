# Handcuffs

Detain pedestrians, escort them on foot and transport them in a vehicle in offline story mode. This project packages the v105-F-voices controls for VODKA 0.8.1 and VISE 0.9.1 on Windows x64, game build 1.0.2.1.

For the original movement and both custom animation sources, see [Original v105 setup](original/README.md). Read the compatibility warning before choosing that variant.

## Controls

| Input | Action |
| --- | --- |
| Aim + T | Order a stop. Each protagonist has a separate shuffled set of voice lines. |
| 1 | Cuff the target or release a nearby detainee. A stopped pedestrian can be cuffed at close range without aiming again. |
| 2 | Ask a detainee to follow. Use T to stop them. |
| F | Use the indicated car door while a detainee is following you. |
| 3 | Send a detainee through the selected open door or close a held door. |
| 4 | Take a passenger out of a seat. |
| 5 | Load or unload at the trunk. |

## Installation

Follow the [setup guide](../../docs/development.md). From the repository root run
`python -I -B tools/gtamods.py build Handcuffs --json`, then pass the returned run directory to
`python -I -B tools/gtamods.py package <run>`. Install the packaged scripts in an isolated offline profile using the [profile guide](../../docs/profiles.md). Keep a backup of your saves. Avoid loading duplicate copies.

The core script only needs VISE. Its [manifest](gtamods.json) includes vise_helpers, body_prop, ui_kit_draw and ui_kit_font. No separate animation pack or gameplay mod is required.

The full package also includes two optional scripts. For custody only, omit both and keep the libraries.

- **HandcuffsLoadout** stages each protagonist's equipment separately for story saves and adds a starter kit including an ES9, a stun gun and explosives. It can change your inventory.
- **HandcuffsSpawn** listens for loadout restoration and selects the ES9 for Lucia on subsequent eligible story loads. It preserves the game's spawn position. Use it with HandcuffsLoadout.

## Verification

Run `python -I -B tools/gtamods.py test Handcuffs` for offline startup and F input checks. The shared version uses entity-relative navigation for short approaches because the straight-line task takes an unsafe packed argument on this build. The SDK also reports the arrest-in-progress query as constant false, so this version omits it.

In a separate offline session check approach angles, door alignment, boarding, trunk entry and exit, voice playback and equipment across story loads. Host tests cannot establish animation quality or save restoration in game.
