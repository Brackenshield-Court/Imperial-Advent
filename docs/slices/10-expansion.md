# Slice 10: Expansion, Terran Worlds, Two-Tier Discovery, Building Controls & Recipe Grace

## 1. Task and context

Slices 1–9 built galaxy generation, movement, the economy, ship classes, shipyards, refuelling, exploration and fog of war, and autonomous logistics. Slice 10 adds expansion: outposts and colonies founded by dedicated ships, a new terran planet type with a guaranteed terran homeworld, two-tier discovery, and building pause, demolish, and recipe-switch grace.

## 2. Before writing code

- Read `AGENTS.md`, `docs/ROADMAP.md`, and `docs/decisions.md`.
- Write acceptance tests (`tests/test_expansion.gd`) before implementation and confirm they fail before implementation.
- Preserve earlier tests, except assertions that pinned behavior this slice intentionally changes (listed in section 7).

## 3. Objective

1. **Outposts and colonies:** Fleets with `TEST-outpost` or `TEST-colony` ships claim surveyed planets, deliver starter supplies and fleet cargo, and join logistics and refuelling immediately.
2. **Terran worlds:** `terran` planets appear across the galaxy, and the default homeworld is a terran colony of size 3 or more with two solar arrays (12 produced, 1 used, 11 free).
3. **Two-tier discovery:** An explored system shows planet count, names, and types; only a survey reveals size, slots, and deposits, and unlocks colonization.
4. **Building management:** Pause and resume buildings, demolish buildings, and refund reserved inputs when a recipe is switched within 2 ticks of the cycle start.

**Done when:** A player can survey a planet, colonize it or establish an outpost, see starter supplies and a free solar array appear, have it join autonomous logistics and refuelling, pause and demolish buildings, and see two-tier fog gating.

## 4. Data model and content

- `content/galaxy.json`: `planet_types` is `["terran", "rocky", "gas_giant", "icy", "asteroid_belt"]`.
- `content/resources.json`: `terran` is appended to the `planet_types` of titanium ore, tungsten ore, uranium ore, and volatiles.
- `content/buildings.json`: every building that allows `rocky` also allows `terran`.
- `Planet.settlement_type`: `""`, `"outpost"`, or `"colony"`; serialized in `to_dict()`.
- `Planet._sync_default_slots()`: terran planets get `planetary_slots = size + 3` and `orbital_slots = size + 1`. Other types are unchanged.
- `Planet.is_surface()`: true for `terran`, `rocky`, and `icy`.
- `BuildingInstance.paused` (default false) and `BuildingInstance.recipe_started_tick` (default -1), both serialized.

## 5. Commands and events

### `ColonizePlanet` (`fleet_id`, `planet_id`, `mode` = `"auto"`)
- Requires an existing fleet that is not in transit and is in the planet's system, and an existing planet.
- When empire knowledge is initialized, the planet's system must be `surveyed`.
- `colony` requires a colony-role ship, a surface planet, and either an unowned planet or an owned outpost (upgrade).
- `outpost` requires an outpost-role ship and an unowned planet, on any planet type.
- `auto` picks `colony` when the colony rules pass, otherwise `outpost` when the outpost rules pass, otherwise rejects.
- Execution sets owner 1 and the settlement tier, adds starter supplies (outpost: 20 titanium, 10 fuel; colony: 40 titanium, 15 tungsten, 20 fuel), moves all fleet cargo to the planet, places one free `solar_array` if the planet has none and an orbital slot is free, consumes the first matching ship, removes the fleet if it becomes empty, registers the planet as owned and active, and emits `PlanetColonized`.

### `SetBuildingPaused` and `DemolishBuilding`
- Both require an owned planet and an existing building instance.
- A paused building produces no energy, uses no energy, pays no upkeep, extracts nothing, does not advance its recipe, and does not advance the ship queue if it is a shipyard. Recipe progress and reserved inputs are preserved. Energy is recomputed immediately. Emits `BuildingPausedChanged`.
- Demolish removes the building, frees its slot immediately, gives no refund, recomputes energy, and emits `BuildingDemolished`.

### Recipe-switch grace
- `EconomySystem.RECIPE_SWITCH_GRACE_TICKS = 2`.
- Reserving inputs records `recipe_started_tick = state.tick`.
- Switching to a different recipe while inputs are reserved refunds the old recipe's inputs if `state.tick - recipe_started_tick <= 2`. `RecipeChanged` includes `refunded`.

### Outpost building rule
- On an outpost, `PlaceBuilding` and `QueueBuilding` allow orbital buildings and planetary extractors, and reject other planetary buildings with "Outpost cannot support heavy planetary industry; upgrade to a colony".
- Owned planets with an empty settlement type (legacy fixtures) keep full industry.

## 6. Homeworld and discovery

- `create_sandbox()` is unchanged apart from marking its owned planets as colonies.
- `create_default_game()` chooses an existing terran planet of size 3 or more in the home system, otherwise the largest surface planet, otherwise the legacy home planet. It restores the legacy home planet's generated geography if it picks a different planet, then promotes the chosen planet to `terran`, size at least 3, settlement `colony`, titanium ore at least 1, stockpile fuel 80, titanium 100, tungsten 80, uranium 10, and buildings 2 × solar array plus titanium mine.
- System view and planet view show planet type on explored systems and hide size, slots, and deposits until surveyed, with the text "Unsurveyed — send a scout to survey size, slots, and deposits".
- Planet view shows the settlement tier and, on surveyed eligible planets, Colonize and Establish Outpost buttons. Each owned building row has Pause/Resume and Demolish. Fleet panel offers Colonize and Establish Outpost for a selected planet in the fleet's surveyed system. The event log formats the three new events.

## 7. Earlier tests updated

These assertions pinned behavior that Slice 10 intentionally changes:
- `test_galaxy_generation.gd`: allowed planet types and resource planet types now include `terran`.
- `test_economy_extraction.gd`: building `allowed_planet_types` include `terran`; generated terran planets expect `size + 3` planetary slots; the default-game planet view expects energy `12 / 1`, finds the titanium mine by id rather than by building index, and the brownout fixture uses more consumers and slots because the homeworld now has 11 free energy; hidden-deposit text is now "Unsurveyed".
- `test_production_and_construction.gd` and `test_shipyards_and_refuelling.gd`: building `allowed_planet_types` include `terran`.
- `test_playtest_fixes.gd`: default homeworld checks expect terran, size at least 3, and two solar arrays; the seed 1 loop expects three solar arrays after building one; explored deposit guidance text is now "Unsurveyed".
- `test_exploration_and_fog.gd` and `test_ui_smoke.gd`: hidden-deposit checks look for "Unsurveyed".

## 8. Verification

- `tests/test_expansion.gd` covers content and serialization, terran homeworlds for seeds 1–20, sandbox stability, outposts, colonies and upgrades, colonization rejections, outpost building rules, pause and demolish, recipe grace at 0–3 ticks, two-tier discovery UI, expansion UI, a five-seed end-to-end run (scout surveys a neighbor, a colony ship colonizes, an automatic hauler supplies the colony), and a 2,000-system scale run.
- `tests/check.sh` must pass with no `SCRIPT ERROR`s.
