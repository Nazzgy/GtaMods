# Shared Luau modules

Declare a shared dependency by name under `dependencies.shared` in [the project manifest](../docs/manifests.md) or use `shared.txt`. Include transitive dependencies once. For example, `gm_vehicles` also needs `gm_entities`. Rebuild all consumers together when changing a deployed library.

The shared library starts with [gm_snapshot](luau/gm_snapshot.luau), a read-only player and world snapshot used by [DevTools](../mods/DevTools/scripts/GtaModsDevTools.luau). It targets VISE 0.9.5. Keep native calls on the script tick. Avoid reading at render frequency.

For a Luau project, list `gm_snapshot` on its own line in `shared.txt` next to the project's `scripts` folder. The CLI copies only explicitly declared modules to `stage/scripts/lib` before validation and testing. Build, deploy and package use the same staged bytes. A duplicate module or a name outside `gm_[a-z0-9_]+` fails staging. Nightshift has its own existing native build and staging process.

```lua
local Snapshot = require("gm_snapshot")
local elapsed = 0
vise.on_tick(function(dt)
    elapsed += dt
    if elapsed < 1 then return end
    elapsed = 0
    local state = Snapshot.read(vise.native)
    if state.player and state.pos then
        -- Consume state.pos.x, state.pos.y and state.pos.z here.
    end
end)
```

Each call returns a fresh table. `native` reports bridge availability, `player` requires an existing player entity, and `errors` counts failed reads. Optional values are `pos`, `heading`, `inVehicle`, `health`, `interior`, `clock.hour`, `clock.minute` and `previousWeather`. Treat absent fields as unknown. The weather hash identifies the previous weather type. A valid player does not guarantee input or a ready save. The module never retains a player handle or changes game state.

Use `playerAbsent == true` to detect confirmed loss. Only an explicit negative existence check on a valid player handle sets this field. A missing handle, unavailable bridge or failed check also returns `player = false` but leaves `playerAbsent` unset. [Interaction](../examples/Interaction/README.md) disables input during these gaps and preserves the current visit. A snapshot cannot identify a switch between two valid players across ticks.

Run `python -I -B tools\gtamods.py test DevTools` for the [snapshot tests](../mods/DevTools/tests/snapshot.test.luau), lifecycle checks and integration with telemetry.

## Other modules

| Module | Responsibility | Example |
| --- | --- | --- |
| [gm_entities](luau/gm_entities.luau) | Validate entity handles and check model availability without requesting assets | [Diagnostics](../mods/DevTools/scripts/lib/dev_diagnostics.luau) |
| [gm_vehicles](luau/gm_vehicles.luau) | Read the player's current vehicle and speed. Declare `gm_entities` alongside it. | [Entity tests](../mods/DevTools/tests/entities.test.luau) |
| [gm_interaction](luau/gm_interaction.luau) | Measure distance and check whether an on-foot player is in range | [Interaction](../examples/Interaction/README.md) |
| [gm_input](luau/gm_input.luau) | Release-to-arm input edges and debounce | [Gamepad tests](../examples/Interaction/tests/gamepad.test.luau) |
| [gm_ui](luau/gm_ui.luau) | Display temporary HUD messages with explicit clearing | [UI tests](../examples/Interaction/tests/ui.test.luau) |
| [gm_phone](luau/gm_phone.luau) | Register, poll and clean up a phone app | [PhoneNotes](../examples/PhoneNotes/README.md) |
| [gm_storage](luau/gm_storage.luau) | Validate and persist namespaced script preferences, independent of character saves | [Storage tests](../examples/PhoneNotes/tests/storage.test.luau) |
