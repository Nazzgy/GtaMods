# Nightshift Lab 0.4.5

Target GTA VI 1.0.2.1 in offline story mode on Windows x64 with VISE 0.9.5. Load a single Luau entry point and the NightshiftPocket plugin. Use the game's phone, map and interaction prompts. Do not bind F4, display a desktop panel, move the player or change the garage doors.

## Planned story unlock

The intended unlock is the story move to Vice City. Verify a reliable story flag on both sides of that transition before enforcing it. Do not infer the move from map position, progress percentage or availability of one buyer. The test build remains accessible before the move.

## Supply runs

- Calling Mia outside the garage starts a run if no station request or inventory transfer is pending. A second call cancels the active run anywhere. Inside, keep Mia's $80 cooler order available when no run is active. The Nightshift tile targets the current objective during a run.
- Allow 15 active minutes for pickup and a fresh 15 minutes on first taking the driver's seat. Track total time for the receipt. Reboarding cannot extend the return leg. On completion, cancellation or loss, clear the route only if the player still targets the current job marker. Leave other destinations alone.
- Choose a complete load that fits. Alternate between San4San in La Perle (two kits) and Kolt in Port Gellhorn (four kits). Use the stash houses as search origins. Request one Burrito on a nearby road after checking the ground, nearby people and traffic. No scripted enemies or physical cargo pickups.
- VISE queues a vehicle without returning its handle. Match an empty, newly observed van by model, position and heading, then follow only that handle. Check the driver's seat and the player's current vehicle. The player must first drive it near the pickup and stop outside the shutter for one continuous second at no more than 0.5 m/s.
- Recheck space at handoff. Keep the entire load pending if blocked. Retire the job before booking kits through the existing save guard, with no money or pocket transfer. Do not replay an uncertain write. Never transfer an unfinished job across saves, player switches or reloads. Release the job marker on exit and leave occupied vehicles alone.

## Garage and phone

- Outside a supply run, route the player to the side entrance of the Abandoned Garage near VCIA when they select Nightshift. The player opens the stock shutter from inside.
- Mia, Nico, Dani, Nightshift Crew and Shift Manager queue station requests. A phone selection never spends cash or grants cargo. Recheck the active character, story save, location, station, current offer and on-foot state when the player confirms.
- Keep the doorway clear. Offer work only inside the garage at floor level. Do not accept an interaction from the street, roof, a vehicle or a different station.
- Carry a kit from the supply cooler to the workbench, start the batch and show the timed **NOW!** cue. Leave the finished brick on the same workbench as the scale and test tubes. No second mod table or packing step.
- Expand storage and staff capacity within this garage. Charge the crew wage only for completed work. End the shift when the player leaves or changes character or save.
- Stop a shift on exit even while a brick is waiting or a completed delivery is being confirmed. Discard its queued stop request so it cannot start another shift on return. A completed delivery may settle once.

## Inventory and money

- **Interact** uses the stock **Cocaine** prompt. Only one physical pickup is permitted for a ready batch. Let the title manage the bag, animation and inventory. A direct slot grant was readable as loot in the inventory tree but did not make the character carry a bag.
- Compare bag counts only within one continuous visit to the workbench. A brick acquired elsewhere cannot close a waiting batch. Scope the pickup and split reservation to the loaded save generation and batch. Leaving the room alone must not clear a consumed pickup.
- **E** or **D-pad right** splits the brick into **Coke Baggies**. Quality affects the quantity. Fill the five-item pocket first and put any excess in lab storage. Hold **Shift** or controller **A** while splitting to store the entire batch. Crew shifts use the same pocket-first rule. If the chosen destinations cannot hold the full batch, leave the brick or crew supplies untouched and charge no wages.
- Keep 8, 16 or 24 baggies in the lab at storage levels 0, 1 or 2. Show both counts on the phone and let the player refill at the idle bench in groups of up to four. Confirm a pocket delivery before committing its storage debit. Keep lab inventory separate from carried items across character switches and save reloads. Old saves start with an empty lab stockpile.
- Leave commodity sales and pricing entirely to the story-mode Fence under **Narcotics**. Nightshift has no buyer contact, custom sale interaction or cash reward for goods.
- Keep the bank untouched. Reject unsupported builds, insufficient cash and unavailable inventory. Record pending transactions and never replay uncertain transfers. Keep local seed data private and never import legacy dollars.

## Acceptance checks

The optional LabDebug project runs only when explicitly installed for testing. It may move a living player on foot to the approach, cooler, workbench or upper walkway outside Tyrone's apartment on request. Block movement on load, during character changes, in vehicles and while the phone is open. Do not include it in the Nightshift release. Debug positioning cannot establish a walk through the side door or movement during pickup.

Run the offline VISE suite and native tests. In a separate story save, verify navigation, side-door access, station alignment, timing, both workbench choices, missing-bag behavior, full pockets, crew output and save reload. Check that one brick cannot be collected twice. Verify the Fence offer, commodity removal, bank deposit and pocket cash independently before reporting any payout. Check the personal vehicle's trunk after a reload before reporting a missing bag. Record in-game observations separately from offline test results.

During live tests, leave Escape available for the pause and save menus. If it interrupts desktop automation, stop those inputs and report exactly which checks finished. Do not infer the player's intent from the key alone.

On build 1.0.2.1 a looping grip interrupted walking even with the secondary and movable flags. Never apply a looping carry task to the player. Cancel the brief gesture on input and test that the actor can walk immediately after taking supplies. Track the right hand with the non-colliding kit prop only. Never move or freeze the actor to align a carried object.

The Stash Bag is a child of a carried-bags node under the character. Verify the parent chain and item count. A queued transaction alone does not establish delivery. Check the physical brick on the work surface after streaming and again after reloading. The metal bench's loaded bounding box includes rails above its usable top.

Never use collectible world models as inventory counters. In a live test, the game treated static, non-solid packages on the packing table as genuine loot. Removal then triggered a replacement on the next scene update. Test with full pockets and verify that an item disappearing from a loaded bench cannot trigger a second spawn for that batch. The secondary choice must remove the one physical pickup before requesting any pocket items.
