# Nightshift Lab 0.4.2

Target GTA VI 1.0.2.1 in offline story mode on Windows x64 with VISE 0.9.1. Load a single Luau entry point and the NightshiftPocket plugin. Use the game's phone, map and interaction prompts. Do not bind F4, display a desktop panel, move the player or change the garage doors.

## Garage and phone

- Route the player to the side entrance of the Abandoned Garage near VCIA when they select Nightshift. The player opens the stock shutter from inside.
- Mia, Nico, Dani, Nightshift Crew and Shift Manager queue requests. A phone selection never spends cash or transfers an item. Recheck the active character, story save, location, station, current offer and on-foot state when the player confirms.
- Keep the doorway clear. Offer work only inside the garage at floor level. Do not accept an interaction from the street, roof, a vehicle or a different station.
- Carry a kit from the supply cooler to the workbench, start the batch and show the timed **NOW!** cue. Leave the finished brick on the same workbench as the scale and test tubes. No second mod table or packing step.
- Expand storage and staff capacity within this garage. Charge the crew wage only for completed work. End the shift when the player leaves or changes character or save.

## Inventory and money

- **Interact** uses the stock **Cocaine** prompt. Only one physical pickup is permitted for a ready batch. Let the title manage the bag, animation and inventory. A direct slot grant was readable as loot in the inventory tree but did not make the character carry a bag.
- **E** or **D-pad right** splits the brick directly into pocket **Coke Baggies**. Quality affects the quantity. Respect the five-item limit and reconcile the count after normal game use. Crew shifts produce pocket baggies only.
- Leave commodity sales and pricing entirely to the story-mode Fence under **Narcotics**. Nightshift has no buyer contact, custom sale interaction or cash reward for goods.
- Keep the bank untouched. Reject unsupported builds, insufficient cash and unavailable inventory. Record pending transactions and never replay uncertain transfers. Keep local seed data private and never import legacy dollars.

## Acceptance checks

Run the offline VISE suite and native tests. In a separate story save, verify navigation, side-door access, station alignment, timing, both workbench choices, missing-bag behavior, full pockets, crew output and save reload. Check that one brick cannot be collected twice. Verify the Fence offer, commodity removal and wallet change independently before reporting any payout. Record in-game observations separately from offline test results.

During live tests, leave Escape available for the pause and save menus. If it interrupts desktop automation, stop those inputs and report exactly which checks finished. Do not infer the player's intent from the key alone.

On build 1.0.2.1 a looping grip interrupted walking even with the secondary and movable flags. Never apply a looping carry task to the player. Cancel the brief gesture on input and test that the actor can walk immediately after taking supplies. Track the right hand with the non-colliding kit prop only. Never move or freeze the actor to align a carried object.

The Stash Bag is a child of a carried-bags node under the character. Verify the parent chain and item count. A queued transaction alone does not establish delivery. Check the physical brick on the work surface after streaming and again after reloading. The metal bench's loaded bounding box includes rails above its usable top.

Never use collectible world models as inventory counters. In a live test, the game treated static, non-solid packages on the packing table as genuine loot. Removal then triggered a replacement on the next scene update. Test with full pockets and verify that an item disappearing from a loaded bench cannot trigger a second spawn for that batch. The secondary choice must remove the one physical pickup before requesting any pocket items.
