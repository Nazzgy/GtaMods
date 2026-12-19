# Shared Luau modules

The shared library starts with [gm_snapshot](luau/gm_snapshot.luau), a read-only player and world snapshot used by [DevTools](../DevTools/scripts/GtaModsDevTools.luau). It targets VISE 0.9.0. Keep native calls on the script tick. Avoid reading at render frequency.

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

Run `python -I -B tools\gtamods.py test DevTools` for the [snapshot tests](../DevTools/tests/snapshot.test.luau), lifecycle checks and integration with telemetry.
