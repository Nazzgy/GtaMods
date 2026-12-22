# PhoneNotes

This offline story mode example for GTA VI 1.0.2.1, VODKA 0.8.1 and VISE 0.9.5 adds a **Notes** tile. Select it to mark “Take a sunset photo” done. Select it again to reopen the reminder. The [script](scripts/lib/phone_notes_app.luau) logs the initial state, then requests a four-second toast after each successful change. It never checks the camera, calls game natives or changes money or story saves.

## Test offline

Follow [local setup](../../docs/development.md), then run from the checkout root

```powershell
python -I -B tools/gtamods.py test examples/PhoneNotes
```

The [storage tests](tests/storage.test.luau) exercise VISE script storage and reload the entry script with a seeded JSON file in the SDK workspace. The [phone tests](tests/phone.test.luau) inject a simulated Game UI bridge. They check selection, retry, bridge replacement, cleanup and failed writes. Seeing the tile, selecting it with a controller, seeing a toast and retaining the preference across game launches still need in-game verification.

## Reuse the modules

List both module names in [shared.txt](shared.txt) beside your mod's `scripts` directory. The CLI stages them in `scripts/lib`.

### [gm_phone](../../shared/luau/gm_phone.luau)

- `Phone.new(vise.gameui, name, label, pixels)` takes a unique app name, a display label and a 48 × 48 RGBA8 Luau buffer. Keep the buffer unchanged for future registrations.
- Call `tile:tick(dt)` once per script tick with elapsed seconds. It uploads the icon and registers the tile when the bridge is available. Only a poll returning this tile's positive ID yields `true`. Idle, unrelated IDs and errors yield `false` with an optional reason. A failed registration or a lost ID (`not_found`) retries after three seconds of available ticks. The same bridge can reuse an uploaded icon.
- Changing the bridge generation invalidates both handles. On unload, except during host shutdown, call `tile:cleanup()`. It stops polling, removes the current tile and then releases the picture. A failed removal leaves the picture in place if the tile may still use it. Repeated calls return the original success flag and optional error without touching the bridge again.

### [gm_storage](../../shared/luau/gm_storage.luau)

`Storage.new(vise.storage, "PhoneNotes", { done = false })` declares a boolean preference stored under `PhoneNotes.done`. VISE stores it in `<scripts_dir>/.data/PhoneNotes.json` for this entry script. It applies across characters and save slots using that script file. Namespaces separate keys within a script. They share the script's storage limits.

- Use letters A–Z or a–z, digits and underscores for names. Each default declares a boolean, string or finite number. Invalid declarations raise an error.
- `prefs:get("done")` returns the stored value, or its default if absent. Reads never write. Unknown keys, wrong types and read failures return `nil, reason`.
- `prefs:set("done", true)` writes one matching value and returns `true` only when VISE confirms it. Validation errors and rejected or unavailable writes return `false, reason`. The example leaves unreadable data alone and waits for another selection before trying again.
