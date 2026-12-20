# Nightshift Lab supply run asset guide

**First prototype.** Keep the current Cocaine / Coke Baggie choice. Send the player to a parked Speedo with two small Kolt drums, one canister and one crate visible behind the rear doors. The player delivers the van as a unit. The mission and cargo layout below are proposals for [roadmap issue #2](https://github.com/Nazzgy/GtaMods/issues/2).

## Which products have both forms?

Only **Cocaine** has a confirmed full brick and a consumable baggie in the checked build. A small model or an item with “Baggie” in its name can still be trade goods. The inventory category determines which behavior to test.

| Product | Larger item or package | Smaller form | What the game data supports |
| --- | --- | --- | --- |
| Cocaine | Cocaine `0xE60D02F5` | Coke Baggie `0x86C4F67D` | Verified in Nightshift. The brick goes in a Stash Bag and the consumable goes on the item wheel. |
| Acid | Acid `0x1447376B` | Acid Baggie `0xAFE9DBAA` | Both are commodities. The smaller item has no model specified in the item table. No verified pocket effect or conversion. |
| Crystal | Crystal `0x446B2FFD` | Unnamed commodity `0xE9B7B1C7` | The large model is `prop_am_com_drugs_meth_bagged_01a`. The small model `prop_am_drugs_bag_crystals_01a` is also used by mission item `0xFBABE0BC`. Check the item ID after collection. |
| Weed | Weed `0xBEFB879F` | Joint `0xA1DE5A95` | A commodity and a consumable exist. A visual alternative is `prop_am_weed_bag_01a`. A Weed-to-Joint recipe would be a mod feature. |
| Ecstasy / Molly | Ecstasy `0xED5FEE9F` | Molly `0xF7E34C21` | Both are commodities. The large model is spelled `prop_am_com_drugs_ecstacy_bagged_01a`. The separate `prop_am_com_drugs_molly_bag_small_01a` model has no confirmed item link. |
| Crack | `prop_am_drugs_crack_cake_01a` | `prop_am_crack_bag_01a` | Two props. No matching named commodity and consumable pair found. |

Other named commodities in the same catalogue group as Cocaine include **Anabolics**, **Cannabis Vape Oil**, **Pills**, **Purple Drank** and **Shrooms**. No matching consumable baggie was identified for any of them. Generic Bag of Drugs and Stash Bag of Narcotics entries do not identify a product.

### Three different cocaine interactions

- **Take whole.** The current [bench](scripts/lib/ns_props.luau) creates `prop_am_com_drugs_coke_bagged_01a`. The [bag reader](scripts/lib/ns_bag.luau) verifies the Cocaine ID. The catalogue lists the smaller `prop_am_com_drugs_coke_bagged_01b` against both Cocaine and Skimmed Brick of Cocaine. Do not infer the result from a suffix or swap the tested pickup on that basis.
- **Split at the bench.** The [collection code](scripts/lib/ns_collection.luau) removes the single world pickup before granting baggies. The [pocket reader](scripts/lib/ns_pocket.luau) checks the real stack. The five-item pocket limit and lab overflow still apply.
- **Skim a carried brick.** [Story-mode guides](https://gtasixfan.com/gta-6-skim-stash-bags) describe one baggie plus a lower-value Skimmed Brick of Cocaine (`0xD298FD10`). Half Brick Cocaine (`0xC4068DE5`) is a separate commodity. Test skimming independently of the mod's full split. Never grant a second reward for the same interaction.

## Cargo for the rear doors

The item catalogue includes **Tub of Chemicals** (`0x9A821808`, commodity). Its record supplies no model name. Test it as a potential native inventory item separately from the visible cargo. No direct mapping to any drum below is established.

Dimensions are model-local X × Y × Z in centimetres, calculated from the archetype bounding box. These measurements help with placement. They do not prove clearance, physics or trunk compatibility.

| Model | Bounds (cm) | Suggested role |
| --- | --- | --- |
| `prop_am_barrel_gang_kolt_01a` | 40.6 × 40.7 × 69.7 | First choice for two small gang drums |
| `prop_am_barrel_gang_kolt_01b` | 45.6 × 40.4 × 68.2 | Wider small variant |
| `prop_am_barrel_gang_kolt_01d` | 40.6 × 40.4 × 68.2 | Alternate small variant |
| `prop_am_barrel_gang_kolt_02a` | 58.6 × 58.7 × 88.5 | Large drum for a second loadout |
| `prop_am_barrel_gang_kolt_02b` | 58.6 × 59.0 × 87.4 | Alternate large drum |
| `prop_am_barrel_gang_kolt_pile_02a` | 136.2 × 121.0 × 104.2 | One grouped prop for a gang warehouse or a wider van |
| `prop_am_barrel_plastic_02a` | 45.6 × 40.1 × 69.7 | Generic small drum |
| `prop_am_barrel_plastic_01a` | 58.6 × 58.6 × 88.5 | Generic large drum |
| `prop_am_barrel_metal_01a` | 59.2 × 59.2 × 88.0 | Industrial variant |
| `prop_am_barrel_biohazard_02a` | 45.6 × 40.4 × 69.8 | Distinct marked cargo |
| `prop_am_solvent_container_01a` | 38.2 × 36.1 × 42.4 | Squat canister visible by the doors |
| `prop_am_jerrycan_01a` | 34.6 × 16.4 × 46.7 | Narrow filler beside a drum |
| `prop_am_ld_drugs_meth_crate_01a` | 29.6 × 41.6 × 24.6 | Small supply crate already referenced by Nightshift |
| `prop_am_vials_crate_01a` | 66.9 × 83.9 × 43.6 | Larger crate for a separate mission |
| `prop_am_lsd_equipment_box_01a` | 29.1 × 30.9 × 39.4 | Equipment case |
| `prop_am_clutter_chemicals_01a` | 52.1 × 36.8 × 33.2 | Group of containers for staging |
| `prop_am_clutter_chemicals_01b` | 42.2 × 21.4 × 18.2 | Current cooler dressing |
| `prop_am_clutter_chemicals_01c` | 36.7 × 21.5 × 16.4 | Small shelf dressing |
| `prop_am_pool_chemical_container_01a` | 14.6 × 14.6 × 27.4 | Individual container |
| `prop_am_tubs_drugs_01a` | 71.2 × 123.5 × 17.5 | Low grouped tubs for a depot |

All six Kolt models are in `level_design/am_ld_drugs`. The two `01a` drums can sit toward the cab. Place the lower canister and small crate at the rear so the player can see all four pieces when the doors open. With 4 cm between objects and rows, this arrangement needs approximately **85.2 × 86.3 × 69.7 cm** before adding wall, wheel arch and door clearance. Measure the actual interior before fixing offsets.

For table details the same catalogue contains `prop_am_coke_ingredient_02a`, `prop_am_coke_ingredient_02b`, `prop_am_crack_ingredient_01a`, `prop_am_crack_ingredient_01b`, `prop_am_sulfuric_acid_01a` and `prop_am_drugs_jar_01a`. These are visual asset names only. Keep the existing fictional Flux and Nyx labels for gameplay. Leave the Cellerica bulk box out of the cargo.

## First supply run

1. **Get a lead.** Start with [Mia's existing phone contact](scripts/lib/ns_phone.luau). A future mission list and a direct call should start the same job. The player sees the site, vehicle and expected supplies before setting out. Keep the cooler available until failed runs are recoverable.
2. **Find the van.** Scout Biker Hideout and Farm Fix Meth Lab from the [VISE location catalogue](https://github.com/letilav0/VISE/blob/v0.9.1/plugins/vise-menu/src/world_poi_catalog.hpp). Verify a clear parking space and an exit on site. A map marker alone does not establish a safe spawn point.
3. **Inspect the cargo.** Try Vapid Speedo (`speedo`) first, then Declasse '98 Burrito (`burrito`) and Vapid Rumpo (`rumpo`). The vehicle catalogue gives them the same layout key and lists delivery shelving variants. Check empty and shelved interiors, door motion, braking, turning and unloading. The previous [CarryLab vehicle work](https://github.com/Nazzgy/GtaMods/blob/e355faccff79a0511880208659a6b6c6bf17c86b/mods/CarryLab/CONTINUATION.md) tested an NPC in a sedan, leaving van props unverified.
4. **Deliver once.** Track the specific mission van after the [queued spawn](https://github.com/letilav0/VISE/blob/v0.9.1/docs/luau-cookbook.md#putting-a-vehicle-in-the-world) resolves. Keep one cargo record per job. The visible drums represent that record. They must never grant independent pickups or overwrite personal Stash Bags. On delivery check capacity, credit the load once and show the remaining space.
5. **Test failures.** Try a different van of the same model, a destroyed vehicle, a full lab, a repeated drop-off and a reload before and after delivery. Verify that only a completed delivery changes stock.

## Sources and limits

Checked the [RAGE Tools data snapshot](https://github.com/ragetools/vi-data/tree/83e3ab27f58fd6afef54bd1ba0d0a09052468b33) for build `xboxsx-930`. Cross-check the [item IDs and categories](https://github.com/ragetools/vi-data/blob/83e3ab27f58fd6afef54bd1ba0d0a09052468b33/items.json), [model groups and bounds](https://github.com/ragetools/vi-data/blob/83e3ab27f58fd6afef54bd1ba0d0a09052468b33/objects.json) and [vehicle parts](https://github.com/ragetools/vi-data/blob/83e3ab27f58fd6afef54bd1ba0d0a09052468b33/vehicles.json). Catalogue prices do not establish a Fence offer. See the [Nightshift playtest record](../../docs/knowledge.md#phase-one-on-vise-091) for the behaviors actually observed in story mode.
