# Interaction

[Interaction.luau](scripts/Interaction.luau) demonstrates a temporary proximity prompt for offline story mode with VISE 0.9.0. Wait on foot for seven consecutive samples within half a metre of the same point. This avoids placing the marker during the transient spawn sequence. The last sample becomes the center of a fixed three-metre sphere. The example creates no map blip or world object.

Within that sphere and outside a vehicle, center the left stick and **hold it up or down for 0.30 seconds**. Alternatively, release **E** or **R3** and press it once. The HUD shows a one-second confirmation and the script logs `[Interaction] Marker acknowledged`. Leaving the sphere or entering a vehicle resets the acknowledgement. Losing the player clears the marker. The script writes no saves and leaves normal game controls active. The stick can move the player and R3 may turn the camera.

## Read a gamepad action

Each input arms independently. The example reads game actions on pad 0 and never sends input. Remapped controls can trigger the same actions.

- **Left stick** uses `PAD::GET_CONTROL_NORMAL` for `INPUT_MOVE_UD`. The [hold detector](scripts/lib/interaction_axis.luau) requires a neutral sample (magnitude at most 0.15), then at least 0.30 seconds in one direction at magnitude 0.30 or higher. A dip or reversal restarts timing. A failed read, a value outside the finite range from −1 to 1 or a tick gap over 0.20 seconds requires a new neutral sample. A successful hold logs `[Interaction] Axis acknowledged ms=<integer>` before the marker message.
- **R3** uses `PAD::IS_CONTROL_PRESSED` for `INPUT_LOOK_BEHIND`. A successful press logs `[Interaction] R3 acknowledged ms=<integer>` before the marker message. An isolated VODKA run on the Standard layout recorded movement but no R3 acknowledgement after a scripted `RIGHT_STICK` press. The cause remains unknown.

Only one action can succeed per visit. If inputs coincide, E takes priority, followed by R3 and the vertical axis. E logs only the marker message. A failed button read disarms R3. Missing or invalid VISE uptime prevents either timed acknowledgement.

The script logs `[Interaction] Marker nearby ms=<integer>` on first eligibility and `[Interaction] Axis significant ms=<integer>` on the first qualifying magnitude, each at most once per script instance. These diagnostics contain no coordinates. All timestamps use VISE uptime in milliseconds, which can differ from the age of the VODKA process. Only the acknowledgement records acceptance of an action. It cannot identify the device or prove HUD visibility.

## Reuse the helpers

List the modules you need in [shared.txt](shared.txt). Use seconds for all durations and tick deltas.

| Module | Usage |
| --- | --- |
| [gm_interaction](../../shared/luau/gm_interaction.luau) | `distance(a, b)` takes two points with finite `x`, `y`, `z` and returns a 3D distance or `nil`. `eligible(state, target, radius)` requires a [gm_snapshot](../../shared/luau/gm_snapshot.luau) result with an available bridge, an existing player, a position inside or on the radius and `inVehicle == false`. It cannot establish player control or save readiness. |
| [gm_input](../../shared/luau/gm_input.luau) | Create one `new(key, debounce)` per binding. Run `:poll(vise.input, dt, enabled)` every tick. A key must be observed up while enabled before a press can fire. Holds and presses during the debounce window never queue another action. |
| [gm_ui](../../shared/luau/gm_ui.luau) | Call `new(vise.ui)` once at script initialization. Use `:show(text, seconds)` to replace the current line, `:tick(dt)` to expire it and `:clear()` to cancel. Only the HUD callback draws. Without a HUD the example still logs acknowledgements. |

The example samples player state every 0.2 seconds and checks again on a button press or completed hold if that tick has no sample yet.

## Offline check

After [SDK setup](../../docs/development.md#first-setup), run this command from the checkout root.

```powershell
python -I -B tools\gtamods.py test examples/Interaction
```

The [lifecycle tests](tests/lifecycle.test.luau) simulate the player and keyboard in VISE. The [gamepad tests](tests/gamepad.test.luau) check the button native arguments, independent bindings, timing and rejection of stale positions. The [axis tests](tests/axis.test.luau) confirm a sustained input with unchanged player coordinates and reject short, invalid and out-of-range attempts. The [helper tests](tests/helpers.test.luau) cover distance, invalid data and input edges. The [HUD tests](tests/ui.test.luau) exercise callbacks with a substitute draw function. VODKA input, actual visibility and physical controls require separate in-game verification.
