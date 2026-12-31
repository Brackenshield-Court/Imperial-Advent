# Architectural & Design Decisions

## Slice 2 — Seeded Galaxy Generation

1. **Spatial hash grid for placement and candidate edges**
   - System coordinates are placed with minimum spacing enforced through a uniform spatial hash grid (`cell_size = min_system_distance`), keeping map area proportional to `system_count` (`side = maxf(min_dist * 4.0, sqrt(system_count) * min_dist * map_density_scale)`).
   - Candidate hyperlanes are collected from expanding rings around each system's grid cell (~12 nearest neighbors + 1 safety ring) instead of generating all `N*(N-1)/2` pairs, keeping generation fast at 2,000+ systems.

2. **Degree-bounded spanning tree + fallback bridge + optional loops**
   - Phase 1 runs Kruskal's algorithm with Union-Find over sorted local candidate edges, respecting `max_lanes_per_system` (5).
   - If any disconnected component remains after local candidates are exhausted, a fallback loop bridges the smallest remaining component to the closest free-slot node in another component. Because every tree of size ≥ 2 has at least two leaves (degree 1 < 5) and singletons have degree 0 < 5, connectivity within degree 5 is always achievable.
   - Phase 2 adds optional non-tree chords with probability `extra_lane_chance` (`0.35` in `content/galaxy.json`) for loops and alternate routes while keeping dead ends natural.

3. **Content definitions in `content/`, loaded via `ContentLoader`**
   - Tunable galaxy parameters (`content/galaxy.json`) and resource tables (`content/resources.json`) are stored as JSON under `content/` rather than hard-coded in GDScript so balance tweaks require no code changes.
   - `sim/core/content_loader.gd` reads JSON with `FileAccess` (compatible with headless mode and exports), validates required keys and bounds, and explicitly casts JSON float numbers to `int` where needed.

4. **Floating-point division for lane travel ticks**
   - `distance = maxi(1, roundi(a.position.distance_to(b.position)))`
   - `travel_ticks = maxi(1, ceili(float(distance) / float(distance_per_tick)))`
   - Casting before division prevents GDScript integer division from truncating remainders before `ceili`.

5. **Minor amounts of all resources in the home system**
   - Per product direction for Slice 2, the home system guarantees minor deposits of all four starting resources (`titanium_ore`, `volatiles`, `tungsten_ore`, `uranium_ore`) while strictly obeying each resource's allowed `planet_types`.
   - Existing deposits rolled in the home system are capped at `home_guaranteed_richness_max` (`2`), and guaranteed fallback deposits for rare resources (`abundance_weight <= 3`, i.e., `tungsten_ore` and `uranium_ore`) are placed at richness `1`. This enables initial early development across all branches while ensuring the player must expand outward for rich veins (3–5) and scale.
   - All existing `titanium_ore`/`volatiles` at distance 0 and `tungsten_ore`/`uranium_ore` within ≤ 3 jumps requirements are satisfied.

6. **Strict determinism and zero tick overhead**
   - Every random choice uses `WorldState.rng`; global RNG functions (`randi`, `randf`, `shuffle`, `pick_random`) are never used.
   - Resource IDs and edge candidates are sorted deterministically before consuming RNG or mutating state.
   - Generation runs once prior to play and adds no per-system loops to `SimulationEngine.step()`.

7. **Backwards-compatible data classes & no premature discovery flags**
   - New fields on `Lane` (`distance`), `Planet` (`planet_type`, `size`, `deposits`), and `WorldState` (`home_system_id`) use default trailing constructor arguments and are serialized in `to_dict()` (with sorted deposit keys).
   - No `explored` or `known` flags are added; discovery belongs to Slice 8.

## Decisions of 2026-12-29 (Slice 2b cleanup)

1. **Home system has small deposits of all four resources**
   - Decided by the project owner, 2026-12-29.
   - The home system guarantees small deposits of titanium ore, tungsten ore, uranium ore and volatiles. The existing cap of richness 2 remains.
   - Supersedes: the Slice 2 prompt rule that home has only titanium ore and volatiles, with tungsten and uranium within 3 jumps. Confirms Slice 2 decision 5 above.

2. **Rerouting a fleet mid-jump**
   - Decided by the project owner, 2026-12-29.
   - A fleet that receives a new order completes its current jump before following the new order.
   - Supersedes: nothing; this resolves a previously open question.

3. **Cleanup before Slice 3 and removal of an unused setting**
   - Decided by the project owner, 2026-12-29.
   - Complete Slice 2b cleanup before Slice 3. Remove the unused `home_resource_jump_limit` setting.
   - Supersedes: the use of `home_resource_jump_limit` introduced for the old Slice 2 home-start rule.

4. **Development workflow**
   - Decided by the project owner, 2026-12-29.
   - For now, Antigravity builds each slice from a specification, and the result is reviewed before the project owner merges.
   - `docs/ROADMAP.md` and `docs/decisions.md` are authoritative; other copies are summaries. Use a shared slice template, write acceptance tests before code, and end each slice with a learning walkthrough.
   - Supersedes: keeping the roadmap outside the repository.

5. **Godot version**
   - Recorded at the request of the project owner, 2026-12-29.
   - The project uses Godot `4.4.1.stable.official.49a5bc7b6`. Check the installed version before working and stop if it is missing or different.
   - Supersedes: nothing; it narrows the earlier general reference to Godot 4.4.

6. **Earlier hauling prototype**
   - Decided by the project owner, 2026-12-29.
   - Add Slice 6b, an automatic hauling prototype right after Slice 6 and before Slice 7.
   - Supersedes: first building automatic hauling in Slice 9.

7. **Fixed test ship classes**
   - Decided by the project owner, 2026-12-29.
   - Defer the component designer. Use a few fixed base classes named `TEST-<role>`, such as `TEST-hauler` and `TEST-scout`.
   - Supersedes: building the component designer in Slice 7 of the MVP.

8. **Player pressure and logistics controls**
   - Decided by the project owner, 2026-12-29.
   - Use uneven resources, building slots split into planetary and orbital slots, and upkeep. Depletion is undecided and deferred.
   - Players control logistics with both stock targets and priorities.
   - Supersedes: leaving the source of player pressure and the logistics controls undecided.

9. **Production chains and energy**
   - Decided by the project owner, 2026-12-29.
   - Use a recipe model that accepts multiple inputs, so additional resources can enter at any step alongside refining and combining. Specific recipes remain undecided.
   - Refining uses energy rather than fuel. Energy is produced by planetary reactors, power stations and similar buildings. Ships still burn fuel per jump.
   - Supersedes: any earlier assumption or proposal that refining consumes fuel.

## Decisions of 2026-12-29 (Slice 3 pathfinding)

1. **Lane density**
   - Decided by the project owner, 2026-12-29.
   - `extra_lane_chance` and its loader default are `0.05`.
   - Supersedes: `0.35` in Slice 2 decision 2, and resolves the open lane-density question.
2. **Route selection**
   - Decided by the project owner, 2026-12-29.
   - Routes use the lowest total `travel_ticks`, with a deterministic tie-break.
   - Implementation detail: break ties by fewer lanes, then by a fixed rule based on IDs.
   - Routing should leave a small place for fuel limits and fog-of-war restrictions later, without building them now.
   - Supersedes: single-hop-only movement.
3. **Movement events**
   - Decided by the project owner, 2026-12-29.
   - Log departure and final arrival. Intermediate systems emit a separate `FleetPassedThrough` event.
   - Supersedes: nothing.
4. **Rerouting**
   - Decided by the project owner, 2026-12-29.
   - A fleet given a new order mid-jump finishes its current jump, then follows the new route.
   - Supersedes: rejecting all orders while a fleet is in transit. Confirms Slice 2b decision 2.

## Decisions of 2026-12-30 (Slice 4 text UI shell)

1. **Starter sandbox setup (`sim/generation/new_game_setup.gd`)**
   - Decided by the project owner, 2026-12-30.
   - `NewGameSetup.create_sandbox(seed, system_count)` generates a 30-system galaxy and registers one starter `ShipDesign` (`TEST-scout`), one `Ship` (`ISS Pioneer`), and one `Fleet` (`1st Scout Flotilla`) in `home_system_id`, leaving `tick = 0` and empty command/event logs.
   - Keeps `GalaxyGenerator.generate()` focused purely on geography and resources.

2. **`Debug: Reveal Galaxy` temporary UI projection (pre-launch toggle)**
   - Decided by the project owner, 2026-12-30.
   - `DEFAULT_DEBUG_REVEAL_ALL` in `ui/main.gd` defaults to `true` for testing purposes, revealing all systems and planet deposits at startup while allowing the player to toggle it off to preview local-neighborhood visibility.
   - **Pre-launch checklist:** Set `DEFAULT_DEBUG_REVEAL_ALL = false` before launch, or remove this temporary UI projection once Slice 8 implements real `sim/` empire knowledge and fog of war.
   - No `explored` or `known` flags are added to `StarSystem`, `Planet`, or `WorldState` in Slice 4.

3. **Frame-rate-independent tick loop and per-frame step cap**
   - Decided by the project owner, 2026-12-30.
   - `ui/main.gd` drives `SimulationEngine.step()` from `_process(delta)` using a float accumulator scaled by `speed_multiplier` (`1x`, `2x`, `5x`, `10x`), capped at `MAX_TICKS_PER_FRAME = 5` to prevent frame stalls, plus `Pause` (`Space`) and `+1 Tick` single-step controls.
   - Simulation logic remains strictly fixed-tick and independent of frame rate.

4. **UI refresh-on-change discipline**
   - Decided by the project owner, 2026-12-30.
   - UI panels (`GalaxyView`, `SystemView`, `PlanetView`, `FleetPanel`, `EventLogPanel`) refresh only when `state.tick` advances or a user action (selection, view switch, order, filter, toggle) occurs—never on idle `_process` frames.
   - All gameplay mutations go through `SimulationEngine.enqueue_move_fleet(...)`; Event Log filtering (`Show pass-through events`) filters only the displayed list without mutating `WorldState.event_log`.

## Decisions of 2026-12-30 (Slice 5 stockpiles and extraction)

Items 1–5 are **design spec MVP defaults, flagged for project-owner review after Slice 8**. They are provisional implementation choices, not final balance decisions.

1. **Resource and building definitions — MVP default, review after Slice 8**
   - Refined resources are stored in a separate `refined_resources` array so the original `resources` array, `ContentLoader.load_resources()`, and Slice 2 galaxy generation remain unchanged.
   - The eight building definitions, extraction rates, build costs, and build times are those in `docs/slices/05-stockpiles-and-extraction.md`. Deposits do not deplete.

2. **Planetary and orbital slots — MVP default, review after Slice 8**
   - Surface planets (rocky and icy) have `size + 2` planetary slots; gas giants and asteroid belts have none. Every planet has `size + 1` orbital slots.
   - Mines use planetary slots; rigs, volatiles harvesters, and solar arrays use orbital slots. Fission reactors use planetary slots.
   - Default slots follow any planet-type change made during galaxy generation. Explicit constructor slot counts are preserved.

3. **Energy — MVP default, review after Slice 8**
   - Energy is local to each planet, computed every tick, and neither shared nor stored.
   - Solar arrays produce 6 energy; fission reactors produce 20. If total demand exceeds production, every energy-consuming building on that planet stalls until enough energy is available.
   - `energy_consumed` records total demand, including stalled consumers, so a brownout remains visible.

4. **Upkeep — MVP default, review after Slice 8**
   - Fission reactors consume 1 refined uranium after every 24 elapsed ticks (when the clock reaches ticks 24, 48, 72, and so on).
   - Payment is atomic and follows building order. If payment fails, the building stalls and retries each tick, paying and resuming as soon as the required resources are available.

5. **Starter planet and placement — MVP default, review after Slice 8**
   - The first home-system planet with titanium ore becomes the player's home planet, starting with 100 titanium, 40 tungsten, 10 uranium, 80 fuel, one solar array, and one matching titanium extractor.
   - `PlaceBuilding` places a building immediately and free of charge in Slice 5. Slice 6 adds costs and construction queues.

6. **Active-planet economy**
   - `SimulationEngine` tracks only planets with buildings in `_active_planet_ids`, rebuilds that set in `set_state()`, and `EconomySystem` visits those planets in sorted ID order.
   - Building definitions are cached by the engine. Engines with no active planets do not load building content.

## Decisions of 2026-12-30 (Slice 6 production chains and construction)

Items marked **MVP default** are design spec defaults, **flagged for project-owner review after Slice 8**. They are provisional implementation choices, not final balance decisions.

1. **Recipes and production buildings — MVP default, review after Slice 8**
   - `content/recipes.json` defines five recipes with any number of inputs and outputs. `ore_refinery`, `fuel_synthesizer`, and `component_factory` start with their configured default recipes.
   - `hull_parts` is a refined resource made from refined titanium and tungsten. The raw `resources` array is unchanged.
   - Refining uses planetary energy only. The recipe loader rejects ore refinery recipes that consume fuel.

2. **Construction — MVP default, review after Slice 8**
   - `QueueBuilding` pays the full cost from the local stockpile and reserves a planetary or orbital slot immediately.
   - Each planet builds one item at a time, in the order queued. Construction advances during the same tick in which the command is applied, and does not require energy.
   - A completed building can operate during the tick in which it completes. Cancellation and refunds are not implemented.
   - `PlaceBuilding` remains a free, immediate placement command for compatibility.

3. **Production cycles and stalling — MVP default, review after Slice 8**
   - Inputs are deducted atomically when a cycle starts. That same tick counts as the first tick of progress.
   - Extraction and production run in building order, so a later building can use resources produced earlier in the same tick.
   - Missing energy or upkeep pauses production while preserving reserved inputs and progress. Production buildings stalled for missing inputs reserve nothing.

4. **Switching recipes — MVP default, review after Slice 8**
   - `SetBuildingRecipe` resets progress and discards inputs already reserved for the abandoned cycle, without refunding them. The UI does not send a command when the player selects the recipe already in effect.
   - Switching clears a `missing_inputs` stall but preserves energy and upkeep stalls.

5. **Active planets**
   - `_active_planet_ids` includes planets with buildings or a non-empty construction queue. `EconomySystem` visits only those planets, in sorted ID order.

## Decisions of 2026-12-30 (Slice 6b automatic hauling prototype)

Items 1–6 are **design spec MVP defaults, flagged for project-owner review after Slice 8**. They are provisional implementation choices, not final balance decisions.

1. **Stock targets and cargo — MVP default, review after Slice 8**
   - The keep level equals the stock target. A planet requests the difference below its target and offers the difference above it.
   - Only resources with an explicit stock target participate in hauling on that planet. A target of zero offers the entire stock of that resource. This avoids exporting resources for which the player has not set a policy.
   - Missing priority defaults to 1. `TEST-hauler` ships carry 50 units; fleet capacity is the sum of its ships' capacities.

2. **Matching and reservations — MVP default, review after Slice 8**
   - Fleets are considered by ascending fleet ID. Requests sort by priority descending, remaining deficit descending, planet ID ascending, and resource ID ascending. Offers sort by remaining surplus descending and planet ID ascending.
   - Active jobs and queued assignments reserve destination demand until delivery. Only jobs awaiting pickup reserve source surplus.
   - There is no distance limit and no minimum shipment size. With continuous refining, the prototype therefore dispatches some small shipments.

3. **Command timing — MVP default, review after Slice 8**
   - After movement and economy, haulers queue commands for the next tick. Those commands are validated and applied in the normal command phase.
   - A hauler finishes its deliveries before selecting another job and otherwise waits at its current system.

4. **Changing conditions — MVP default, review after Slice 8**
   - If source surplus decreases before pickup, the hauler loads the remaining available amount. If none remains, it waits and retains its job.
   - If a route becomes unavailable during a job, the hauler retains the job and retries on later ticks.
   - Manual movement does not disable automatic hauling; an automatic hauler resumes its job or selects work when idle.
   - `SetAutoHaul` can disable a fleet before pickup and releases that unpicked job. Disabling is rejected while the fleet carries cargo.

5. **Decision visibility — MVP default, review after Slice 8**
   - `HaulSkipped` is emitted when a hauler changes to a new skip reason, including the first tick of transit.
   - While in transit, `last_haul_decision` becomes `Skipped: in transit`, as specified. The original assignment explanation remains in the `HaulAssigned` event.

6. **Prototype fixture — MVP default, review after Slice 8**
   - `NewGameSetup.create_hauling_prototype()` creates Extractor World and Refinery World in directly connected systems, with two automatic haulers.
   - Refinery World is the lowest-ID rocky or icy planet among directly neighboring systems. Extractor World retains its starting mine, and Refinery World continuously consumes ore.
   - The default main scene still starts the normal sandbox. The prototype is exercised by headless tests.

7. **Active tracking**
   - `SimulationEngine.set_state()` rebuilds `_owned_planet_ids` and `_auto_hauler_fleet_ids`. `SetAutoHaul` updates fleet tracking incrementally.
   - Future ownership or fleet-creation commands must call `refresh_planet_tracking()` or `refresh_hauler_tracking()` for affected entities.

8. **Verification**
   - Per project-owner approval, Slice 6b is verified by automated headless tests. Manual playtesting is deferred to the post-Slice-8 review.

## Decisions of 2026-12-30 (Slice 7 fixed ship classes)

Items 1–4 are **design spec MVP defaults, flagged for project-owner review after Slice 8**. They are provisional implementation choices, not final balance decisions.

1. **Fixed ship class definitions — MVP default, review after Slice 8**
   - `content/ship_classes.json` defines `TEST-scout`, `TEST-hauler`, `TEST-outpost`, and `TEST-colony`, replacing the component designer until after the MVP. Their hull, speed, cargo, fuel, build cost, and build time are those in `docs/slices/07-fixed-ship-classes.md`.
   - All four classes have an empty `unlocked_by` field. Costs use refined titanium, refined tungsten, and hull parts; the loader accepts any resource defined in `content/resources.json`.

2. **Validation — MVP default, review after Slice 8**
   - `ContentLoader.load_ship_classes()` validates every required field and rejects the entire file if any entry is invalid. Integral JSON numbers are normalized to integers.
   - Ship build costs must be non-empty, with positive integer amounts. Cargo capacity may be zero; fuel capacity, fuel burn per jump, and build time must be positive.

3. **Default game registration — MVP default, review after Slice 8**
   - `NewGameSetup.create_default_game()` creates a sandbox with the four fixed classes. The starter ship uses `TEST-scout` and starts at that design's full hull (60).
   - Registration assigns design IDs in sorted class ID order, appends after existing designs, and reuses already registered classes when called again.
   - `create_sandbox()` and `create_hauling_prototype()` retain their legacy designs for compatibility. The old starter scout had 100 hull and speed 1.0; the fixed scout has 60 hull and speed 1.5.

4. **Ship Classes view — MVP default, review after Slice 8**
   - The main scene starts a default game and provides a read-only `Ship Classes` view listing every registered design in ascending design ID order.
   - Legacy designs without a role display an unspecified role and no cost.

5. **Backwards compatibility and fuel scope**
   - Existing `ShipDesign` constructor arguments and default values remain unchanged. New fuel fields default to zero.
   - `max_jumps()` returns the whole number of jumps available from a full tank, or zero when fuel burn is not positive. Actual fuel consumption, refuelling, and ship construction are deferred to Slice 7b.
   - Supersedes: the main scene starting with `NewGameSetup.create_sandbox()`; it now uses `NewGameSetup.create_default_game()`.

## Decisions of 2026-12-30 (Slice 7b shipyards and refuelling)

Items 1–5 are **design spec MVP defaults, flagged for project-owner review after Slice 8**. They are provisional implementation choices, not final balance decisions.

1. **Orbital Shipyard — MVP default, review after Slice 8**
   - The Orbital Shipyard uses an orbital slot and 4 energy, and can be built on rocky planets, icy planets, gas giants, and asteroid belts. It costs 50 titanium, 20 tungsten, and 2 hull parts and takes 20 ticks.
   - The default home planet's solar array supplies 6 energy. A shipyard alongside a titanium mine uses 5 energy, leaving little spare power for other buildings.

2. **Starting fuel — MVP default, review after Slice 8**
   - In `NewGameSetup.create_default_game()`, the starter scout begins with a full tank of 40 fuel.
   - `create_default_game()` inherits the existing provisional **80 fuel** starter stockpile from `create_sandbox()`, introduced in Slice 5. This lets the scout fly and return before a Fuel Synthesizer exists.

3. **Ship construction — MVP default, review after Slice 8**
   - `QueueShip` pays the full cost immediately from the local stockpile. Each planet builds one ship at a time in FIFO order, beginning on the same tick as the command. Additional shipyards provide redundancy but do not build in parallel.
   - Missing power, a stalled or missing shipyard, or loss of ownership pauses construction while preserving progress. Cancellation and refunds are not implemented.
   - The completed ship has full hull and fuel and joins a new fleet in the planet's system. Haulers automatically enable hauling.

4. **Fuel and movement — MVP default, review after Slice 8**
   - A move order is rejected unless every fuel-using ship can finish the entire route. Rerouting checks only hops after the current, already-paid jump.
   - Fuel is deducted when each hop departs. Legacy designs with zero fuel burn remain unrestricted by fuel.
   - Pathfinding still chooses the fastest route; it does not search for an alternative route that uses less fuel.

5. **Refuelling — MVP default, review after Slice 8**
   - Idle fleets refuel after the economy phase and before hauling, including on the tick they arrive. Fleets are served in ascending fleet ID order.
   - Each ship takes up to `REFUEL_PER_TICK = 20` fuel per tick from local owned planets, in ascending planet ID order. If one planet runs out, the ship can take the remainder from another local owned planet in the same tick.
   - Refuelling can use any fuel in the stockpile, regardless of stock targets or hauling reservations.

6. **Identifiers and tracking**
   - Ship, fleet, and ship construction counters only increase. `set_state()` synchronizes them with existing entities, and allocation checks again to avoid collisions.
   - `SimulationEngine` tracks idle fleets separately from moving fleets for refuelling.

## Decisions of 2026-12-30 (Slice 8 exploration and fog of war)

Items 1–4 are **design spec MVP defaults, flagged for project-owner review after Slice 8**. They are provisional implementation choices, not final balance decisions.

1. **Empire knowledge storage**
   - Knowledge lives only in `WorldState.system_knowledge` (`system_id -> "unknown" | "known" | "explored" | "surveyed"`), read through `get_system_knowledge()`, which returns `"unknown"` for systems without an entry. It is serialized in `to_dict()` with sorted integer keys.
   - `StarSystem` and `Planet` carry no explored or known flags, so Slice 2 galaxy generation stays deterministic and unchanged.
   - Only `ExplorationSystem` updates knowledge, and knowledge never decreases.

2. **Starting knowledge and starter scout — MVP default, review after Slice 8**
   - `NewGameSetup.create_default_game()` marks the home system `surveyed` and its direct lane neighbors `known`; every other system is `unknown`.
   - The existing single free `TEST-scout` starter fleet (Fleet 1, full fuel, still named `1st Scout Flotilla`) is kept; no duplicate scout is spawned and the fleet was not renamed, to keep earlier tests and fixtures stable.
   - Worlds that never initialize empire knowledge (legacy fixtures built by `create_sandbox()`) skip passive exploration on arrival, which keeps the exact event sequences asserted by earlier tests unchanged.

3. **Exploration and surveys — MVP default, review after Slice 8**
   - A final `FleetArrived` raises the arrived system to at least `explored` and its direct lane neighbors to at least `known`. `SystemExplored` and `SystemDiscovered` are emitted only on transitions; discoveries are emitted in sorted neighbor ID order.
   - Passing through a system (`FleetPassedThrough`) does not explore it; only a final arrival does.
   - `SurveySystem` requires an idle fleet with at least one `role == "scout"` ship in a system below `surveyed`, and rejects a fleet that is already surveying.
   - `SURVEY_TICKS = 4`. The survey counter is set to 4 when the order is applied and decreases by one in the exploration phase of that same tick and each following tick, so the survey completes on its fourth tick. Progress is shown as remaining ticks (`Surveying: 3/4t`).
   - Completing a survey raises the system to `surveyed` and its neighbors to at least `known`.
   - An accepted `MoveFleet` for a surveying fleet cancels the survey. A rejected move leaves it running.
   - Surveys do not consume fuel.

4. **Fog of war display — MVP default, review after Slice 8**
   - With `Debug: Reveal Galaxy` off, GalaxyView lists only systems that are not `unknown`, annotates each with its knowledge level, shows `?` for the planet count of `known` systems, and names unknown lane neighbors `Unknown system`.
   - SystemView lists planets only for `explored` or `surveyed` systems; `known` systems show `Unexplored — send a fleet to explore`.
   - PlanetView shows deposits only for `surveyed` systems.
   - `Debug: Reveal Galaxy` remains a debug override and still defaults to `true` for pre-launch testing. Set `DEFAULT_DEBUG_REVEAL_ALL` to `false` before launch.

5. **Activity scaling**
   - `SimulationEngine` tracks `_surveying_fleet_ids`, rebuilt in `set_state()` from fleets with survey ticks remaining. The exploration phase visits only those fleets, and arrival handling visits only the arrived system and its lanes.

## Decisions of 2026-12-30 (post-Slice-8 playtest fixes)

1. **Homeworld viability — MVP default, flagged for project-owner review after Slice 8**
   - `NewGameSetup.create_sandbox()` selects the home planet among rocky and icy planets of size 2 or greater. Within that group it prefers the first rocky planet with an existing titanium deposit, then the first rocky planet, then the first icy planet.
   - If no such planet exists, it selects the largest rocky or icy planet (the first one on a tie), or otherwise the first planet.
   - If the chosen planet is not rocky or icy, or has size below 2, it becomes rocky with size at least 2, `size + 2` planetary slots, and `size + 1` orbital slots.
   - Every home planet receives a titanium deposit of richness 1 if it has none, and starts with one solar array and one titanium mine. An icy home planet receives this titanium mine only as a starter exception; normal construction rules for titanium mines remain unchanged.
   - Supersedes: Slice 5 decision 5, which selected the first home-system planet with titanium ore. `GalaxyGenerator.generate()` is unchanged.
   - Starter tungsten increases from 40 to 80. The minimum tungsten needed to build a component factory and shipyard and then a TEST-scout is 49, and the component factory continuously consumes tungsten, so 40 left the seed 1 home planet unable to finish its first ship. With 80, the first ship still depends on accumulating refined titanium before building the factory and ordering the shipyard and ship promptly.
2. **Fog of war navigation and display**
   - With `Debug: Reveal Galaxy` off, unknown systems cannot be opened, and planets can be opened only in explored or surveyed systems. The top-bar Planet button is disabled when no accessible planet is selected.
   - The event log names unknown systems `Unknown system`, and GalaxyView shows only the number of visible systems.
   - Hidden deposits now read `Unrevealed — survey this system to reveal deposits`.
3. **Fuel preview**
   - FleetPanel shows the route's required hops against the weakest ship's range and disables `Issue Move Order` when fuel is insufficient.

## Decisions of 2026-12-30 (Slice 9 autonomous logistics)

1. **Separate target and keep levels**
   - `Planet.stock_keep` stores the export threshold per resource. A resource without an explicit keep level uses its stock target.
   - `SetStockTarget` sets keep to the target when keep is omitted or negative, and rejects keep below target.
   - Resources present only in `stock_keep` export above that level and do not request goods.
   - There is still no minimum shipment size.
   - Supersedes: Slice 6b decision 1, where the keep level always equalled the stock target.

2. **Two-tier fuel reserves**
   - `Planet.refuel_reserve` defaults to zero and changes only through `SetRefuelReserve`.
   - Commercial fuel exports stop at `maxi(keep, refuel_reserve)`. Assignment and loading recheck this floor.
   - Ship refuelling can still draw local fuel down to zero.

3. **Fuel-aware hauling**
   - Matching checks both legs against full-tank range and current fuel. Fuel at the source allows refuelling before the second leg.
   - If any candidate is waiting for local refuelling and no job can start, the hauler reports `Skipped: waiting to refuel`; otherwise a fuel failure reports `Skipped: insufficient fuel for route`.
   - An idle hauler blocked by fuel moves to the nearest reachable owned fuel system by hop count, breaking ties by lowest system ID.
   - Feasibility does not require fuel for a return trip after delivery.

4. **Automatic and manual control**
   - `SetAutoHaul(false)` succeeds for any existing fleet, including one carrying cargo. It clears the haul job and reservations, preserves cargo, and sets the decision to `Manual control`.
   - A fleet switched back to automatic with leftover cargo skips until the cargo is unloaded.
   - Manual fleets may load and unload at any local owned planet while idle. Manual loading bypasses keep and refuel reserve. Manual unloading emits `HaulDelivered` with `source_planet_id: -1`.
   - A fleet already in transit continues its current movement when control changes.
   - Supersedes: Slice 6b decision 4, which rejected disabling auto-haul while the fleet carried cargo.

5. **Roadmap split**
   - Slice 13 becomes Basic UI, followed by review and playtesting. The balance and autonomous playthrough gate moves to Slice 14.
   - Upgradable shipyards and fleet auto-reinforcement are added to Slice 11, before save and load in Slice 12.
   - Supersedes: the roadmap entry that made Slice 13 the balance and playthrough gate.


## Decisions of 2026-12-30 (Slice 10 expansion)

1. **Outposts and colonies**
   - `Planet.settlement_type` is `""`, `"outpost"`, or `"colony"`. Owned planets created by new-game setup are colonies.
   - `ColonizePlanet` needs a fleet that is idle in the planet's system. When empire knowledge is initialized, the system must be surveyed.
   - A colony needs a colony-role ship and a surface planet (`terran`, `rocky`, or `icy`), and may upgrade an owned outpost. An outpost needs an outpost-role ship and an unowned planet of any type. Mode `auto` prefers a colony.
   - Starter supplies are 20 titanium and 10 fuel for an outpost, and 40 titanium, 15 tungsten and 20 fuel for a colony. Fleet cargo is delivered too. One free solar array is placed when the planet has none and an orbital slot is free.
   - The matching ship is consumed, and a fleet left empty is removed from the world and from engine tracking. The planet joins the owned and active planet indexes immediately, so logistics and refuelling include it.
   - Outposts allow orbital buildings and planetary extractors, and reject other planetary buildings until upgraded to a colony.

2. **Terran worlds and the homeworld**
   - `terran` is a generated planet type with `size + 3` planetary slots and `size + 1` orbital slots. Terran planets can hold the same deposits as rocky planets plus uranium ore and volatiles, and every building allowed on rocky planets is allowed on terran planets.
   - `create_default_game()` starts on a terran colony of size at least 3 with two solar arrays and one titanium mine (12 energy produced, 1 used). It prefers an existing terran planet of size 3 or more, then the largest surface planet, chosen from generated geography.
   - `create_sandbox()` keeps its legacy rocky or icy homeworld with one solar array. Its owned planets are marked as colonies.

3. **Two-tier discovery**
   - Explored systems show planet names and types. Size, slot counts, and deposits stay hidden until the system is surveyed, with the guidance "Unsurveyed — send a scout to survey size, slots, and deposits".
   - Colonization controls appear only for surveyed planets.

4. **Building pause, demolish, and recipe grace**
   - A paused building produces and uses no energy, pays no upkeep, extracts nothing, and advances neither recipes nor ship construction, while keeping its recipe progress and reserved inputs.
   - Demolishing removes a building and frees its slot immediately, with no refund.
   - Switching a production building to a different recipe refunds the reserved inputs of the abandoned cycle when at most 2 ticks have passed since that cycle reserved them. `RecipeChanged` reports `refunded`.
   - Supersedes: Slice 6 decision 4, where switching recipes always discarded reserved inputs without refund.


## Decisions of 2026-12-30 (Slice 11 logistics at scale, shipyards, and reinforcement)

1. **Distance limits and stuck haulers**
   - `Planet.stock_max_jumps` limits source-to-destination hops per resource; 0 is unlimited. `SetStockTarget` stores an explicit non-negative limit. An omitted or negative limit keeps the stored one; only an explicit 0 makes the limit unlimited.
   - An auto-hauler that is idle and blocked for 12 ticks records its last decision as `stuck_reason` and emits `HaulerStuck` once per reason. Haulers with no unmet demand are idle, not stuck.
   - `HaulingSystem.build_status_board` is read-only and explains each shortage with a fixed reason ladder.
   - The 2,000-system logistics scale test stays in Slice 11.

2. **Upgradable shipyards**
   - Fresh shipyards have 1 slipway and max hull scale 2, so earlier behavior is unchanged for single shipyards.
   - Each active, powered, unpaused shipyard contributes its slipways as parallel slots, assigned from the front of the queue to ships within its hull scale. Two separate shipyards on one planet therefore build two ships in parallel.
   - `QueueShip` requires a shipyard on the planet with sufficient max hull scale. Paused shipyards cannot be upgraded.
   - `TEST-freighter` is a tier-3 large hauler.

3. **Fleet templates, auto-reinforcement, and merging**
   - Auto-reinforcement queues at most one `QueueShip` per missing template slot per tick at the nearest capable, funded owned shipyard, counting queued, pending, and in-flight replacements.
   - Replacement fleets are not auto-haulers. They fly to the parent fleet when current fuel covers the route, otherwise wait for local refuelling or use owned fuel stops along the route. If no progress is possible, they are marked stranded and stop counting toward the template. Automatic orders use only shipyards that can deliver to the parent.
   - `MergeFleets` moves the source fleet's ships and cargo into the target and removes the source. Both fleets must be idle and in the same system, with no active haul job or survey. The merged fleet keeps the target's `auto_haul` setting.
   - Supersedes: the open question on whether to defer the logistics scale test, and informs the open question on fleet splitting and merging by adding merging.


## Decisions of 2026-12-30 (Slice 12 save and load)

1. **Save format**
   - A save is one UTF-8 JSON document with sorted keys and the envelope `format`, `schema_version` 1, `game_version`, `saved_tick`, and `world`.
   - `rng_state`, `seed`, and `last_heartbeat_roll` are stored as decimal strings so 64-bit values round-trip exactly.
   - `StarSystem.position` stays `{"x": ..., "y": ...}`.
   - The full event log is saved. Truncation is post-MVP.
   - Engine indexes are not saved. `SimulationEngine.set_state()` rebuilds them after a load.
   - Any future float field inside a payload or event dictionary must never hold whole values, because whole-number floats are coerced to int on load.

2. **Load safety**
   - `SaveSystem.deserialize` builds a new `WorldState` and returns `ok=false` with a readable error for invalid JSON, a wrong format, a future schema version, or missing world data.
   - The running game is replaced only after a successful load.
   - `_migrate` is a no-op hook for later schema versions.

3. **UI**
   - Save and Load use the quick-save file `user://saves/quicksave.json`. The save list loads any `.json` file in `user://saves/`.
   - `Debug: Reveal Galaxy` remains a UI setting and is not saved.


## Decisions of 2026-12-30 (Slice 13 basic UI)

1. **Graphical views**
   - The galaxy map is the default galaxy view. The text list stays reachable with the List toggle.
   - The map uses the same visible-system list as the text views. Unknown systems are not drawn, and lanes are drawn only when both ends are visible.
   - In-transit fleets are drawn at the lane midpoint because the departure tick is not stored. No simulation state was added.
   - Right-clicking a system with a fleet selected uses the same fuel preview and range guard as the fleet panel.

2. **History and reset**
   - `HistoryRecorder` lives only in the UI. It samples every 6 ticks, keeps 200 samples, and is never saved.
   - After a load or a new game, history starts empty. The UI returns to the galaxy map centered on home, with the selection and breadcrumb cleared.

3. **Debug reveal**
   - `Debug: Reveal Galaxy` still starts on for testing. It must be turned off before launch.

4. **Deferred polish**
   - The sortable logistics table and fleet-panel switches and spin boxes from section 2.6 were not included in this slice.

5. **Candidates for the post-review fix PR**
   - Restyle the shipyard card in the planet view.
   - Once the build has been played, hide the old named planet controls that duplicate figures already shown in the new panels.

6. **Map layers**
   - The galaxy map keeps a static layer for systems, lanes, knowledge rings, and ownership badges, and a dynamic layer for fleets, routes, selection, and hover.
   - The static layer is rebuilt only when visibility, knowledge, ownership, or the galaxy changes. Ownership is keyed on a signature of owned planets, not on the tick.
   - Positions are cached in world space. Pan and zoom are applied with `draw_set_transform`.



## Decisions of 2026-12-30 (review fixes for Slices 9-13)

1. **Simulation**
   - Shipyards are assigned smallest capable hull scale first, so a larger yard stays free for larger hulls.
   - When colonization removes a fleet, the engine clears that fleet from the auto-reinforce and reinforcing indexes in the same tick.
   - The starvation reason uses the same fuel check as job selection (`_job_fuel_status`), so a job that lacks fuel range is reported as "Auto-haulers lack fuel range".

2. **Saves**
   - `deserialize` rejects a schema version below 1, a non-integral schema version, and world data missing `tick`, `systems`, or `planets`.
   - Saves are written to a `.tmp` file in the same directory and renamed over the slot. A failed write leaves the existing slot intact. Temp files are not listed because only `.json` files are shown.

3. **Fog**
   - The logistics board masks system and planet names in unknown systems when Reveal Galaxy is off.
   - An in-transit fleet is drawn at the lane midpoint only when both ends are visible. Otherwise it is anchored on the visible end.

4. **UI**
   - Clicking a planet in the orbit diagram opens the planet view.
   - View > Planet with no valid planet does nothing.
   - The Game menu order is New Game, Save, Load, separator, Quit.
   - The inline Save/Load bar is removed. The Game menu, F5 and F9 replace it. A hidden status label keeps the last save/load message.
   - The shipyard controls sit in a styled card with a progress bar for each queued ship. The button keeps the text "Build Ship" because an earlier test checks that text.
   - The legacy overview, settlement, and stockpile text lines are hidden because the header card, energy bar, and stockpile table show the same figures. They stay in the tree so earlier tests that read their text keep working. Colonize and outpost buttons stay because they are actions.
   - The chart legend shows a colour swatch for each resource. ChartsView keeps its content height inside the existing scroll container.
   - `HistoryRecorder` reuses the engine's cached routes and tracked planets when it is bound to the engine.

5. **Held for Slice 14**
   - Culling inside `_draw()` (worst 4.95 ms in the independent review).
   - The static map layer rebuild of about 16 ms after a knowledge change.

6. **Unchanged**
   - Starting titanium is unchanged, pending a decision.
   - Reveal Galaxy stays on by default.

7. **Starting titanium**
   - Starting titanium 100, unchanged; the plateau at ~46 against the shipyard's 50 is held for Slice 14 by owner decision.
