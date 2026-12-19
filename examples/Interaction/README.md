# Interaction

[Interaction.luau](scripts/Interaction.luau) demonstrates a temporary proximity prompt for offline story mode with VISE 0.9.0. The first valid player position outside a vehicle becomes the center of a three-metre sphere. The marker is just a point in memory. The example creates no map blip or world object.

Within that sphere and outside a vehicle, release **E** or **R3** and press it once. The HUD shows a one-second confirmation and the script logs `[Interaction] Marker acknowledged`. Leaving the sphere or entering a vehicle resets the acknowledgement. Losing the player clears the marker. The script writes no saves and leaves normal game controls active, so R3 may also turn the camera.

## Read a gamepad action

The script watches `INPUT_LOOK_BEHIND` (R3 on the default pad layout) through `PAD::IS_CONTROL_PRESSED` on pad 0. This reads the game's action, which can also come from a remapped control. VODKA names the right-stick click `RIGHT_STICK` in its input scripts. The example never sends input.

Each binding arms independently after a release. When R3 alone has a new press and the player is still eligible, the script logs `[Interaction] R3 acknowledged ms=<integer>` immediately before the marker message. The number is VISE uptime in milliseconds, which can differ from the age of the VODKA process. The line establishes that the script accepted the action. It cannot identify the device or prove that the HUD was visible.

If both buttons have a new press on the same tick, E takes precedence and only the marker message appears. A failed control read disarms R3. A missing or invalid uptime prevents an R3 acknowledgement. E remains independent of both checks.

## Reuse the helpers

List the modules you need in [shared.txt](shared.txt). Use seconds for all durations and tick deltas.

| Module | Usage |
| --- | --- |
| [gm_interaction](../../shared/luau/gm_interaction.luau) | `distance(a, b)` takes two points with finite `x`, `y`, `z` and returns a 3D distance or `nil`. `eligible(state, target, radius)` requires a [gm_snapshot](../../shared/luau/gm_snapshot.luau) result with an available bridge, an existing player, a position inside or on the radius and `inVehicle == false`. It cannot establish player control or save readiness. |
| [gm_input](../../shared/luau/gm_input.luau) | Create one `new(key, debounce)` per binding. Run `:poll(vise.input, dt, enabled)` every tick. A key must be observed up while enabled before a press can fire. Holds and presses during the debounce window never queue another action. |
| [gm_ui](../../shared/luau/gm_ui.luau) | Call `new(vise.ui)` once at script initialization. Use `:show(text, seconds)` to replace the current line, `:tick(dt)` to expire it and `:clear()` to cancel. Only the HUD callback draws. Without a HUD the example still logs acknowledgements. |

The example samples player state every 0.2 seconds and checks again on an accepted key edge if that tick has no sample yet.

## Offline check

After [SDK setup](../../docs/development.md#first-setup), run this command from the checkout root.

```powershell
python -I -B tools\gtamods.py test examples/Interaction
```

The [lifecycle tests](tests/lifecycle.test.luau) simulate the player and keyboard in VISE. The [gamepad tests](tests/gamepad.test.luau) supply simulated responses to the game native and verify its arguments, independent bindings, timing and rejection of stale positions. The [helper tests](tests/helpers.test.luau) cover distance, invalid data and input edges. The [HUD tests](tests/ui.test.luau) exercise callbacks with a substitute draw function. A live VODKA input script, actual visibility and physical input require separate in-game verification.
