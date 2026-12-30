# Slice 5: Stockpiles and Extraction

## 1. Task and context

Slice 4 delivered the playable text UI shell (`ui/main.tscn`) over the deterministic simulation core (`sim/`), seeded 30-system galaxy generation (Slice 2), and multi-hop pathfinding (Slice 3).

Slice 5 introduces the foundation of the planetary economy: data-driven resource and building definitions in `content/`, per-planet stockpiles, planetary and orbital building slots, deposit-based extraction, instantaneous planetary energy, daily upkeep, and a live Planet View display—while keeping per-tick work scaled strictly to active planets.

## 2. Before writing code

- Read `AGENTS.md`, `docs/ROADMAP.md`, and `docs/decisions.md`.
- Write acceptance tests (`tests/test_economy_extraction.gd`) before writing the simulation implementation, and confirm they fail before implementation.
- Preserve bit-for-bit Slice 2 galaxy generation determinism: existing galaxy generation tests must continue passing without edits.

## 3. Objective

Deliver data-defined stockpiles, building slots, extraction, energy, and upkeep so that:
1. All 8 starting resources (4 raw deposits + 4 refined goods) and the Slice 5 building roster live in `content/resources.json` and `content/buildings.json` and load via `ContentLoader`.
2. Planets track ownership (`owner_id`), split `planetary_slots` / `orbital_slots`, per-planet `stockpile`, `buildings`, and `energy_produced` / `energy_consumed`, all serialized deterministically via `to_dict()`.
3. `EconomySystem.step()` runs only on active planets (`_active_planet_ids`), extracting resources proportional to deposit richness (`base_output_per_tick * richness`), checking planetary energy balance, and evaluating daily upkeep every 24 ticks.
4. `NewGameSetup.create_sandbox()` starts the player with an owned home planet, starter stockpile, 1 `solar_array`, and 1 starter extractor matching a home deposit so stockpiles visibly grow on tick advancement.
5. `PlanetView` displays ownership, planetary/orbital slots, energy balance, stockpiles, and buildings (replacing the Slice 4 placeholder).
6. All existing tests plus `tests/test_economy_extraction.gd` and `./tests/check.sh` pass with zero `SCRIPT ERROR`s.

## 4. Rules that apply

- **Strict `sim/` vs. `ui/` boundary:** All new sim classes under `sim/` extend `RefCounted` or `Resource` and implement `to_dict() -> Dictionary`.
- **Commands only:** Placing a building during play goes through `Command.TYPE_PLACE_BUILDING` processed by `SimulationEngine`.
- **Scale with activity:** `SimulationEngine` tracks `_active_planet_ids` (planets with at least one building). `EconomySystem.step()` iterates only over `_active_planet_ids`, never over `state.planets.values()`.
- **No premature discovery flags:** Do not add `explored` or `known` flags to `StarSystem` or `Planet` (reserved for Slice 8).
- **Backwards compatibility:** New fields on `Planet` have safe defaults so Slice 1–4 tests remain untouched and green.
- **Public repository hygiene:** No personal names, internal metadata, or secrets in code, docs, commits, or PR descriptions.

## 5. Scope and data

### 5.1 Resources (`content/resources.json` & `ContentLoader`)
- Keep the existing `"resources"` array unchanged (`titanium_ore`, `tungsten_ore`, `uranium_ore`, `volatiles`) so `ContentLoader.load_resources()` and `GalaxyGenerator.generate()` remain bit-for-bit identical for Slice 2 seeds.
- Add a `"refined_resources"` array to `content/resources.json` with 4 entries (each with `id`, `name`, `unlocked_by: ""`):
  - `titanium` ("Titanium")
  - `tungsten` ("Tungsten")
  - `uranium` ("Uranium")
  - `fuel` ("Fuel")
- Add `ContentLoader.load_all_resources(path: String = RESOURCES_PATH) -> Array[Dictionary]` returning all 8 resources (raw + refined) with duplicate-ID and required-key validation.

### 5.2 Buildings (`content/buildings.json` & `ContentLoader`)
Add `content/buildings.json` and `ContentLoader.load_buildings(path: String = BUILDINGS_PATH) -> Dictionary` (keyed by `id`). Each building entry has:
`id`, `name`, `slot_type` (`"planetary"` | `"orbital"`), `allowed_planet_types` (`Array[String]`), `extracts_resource` (`String`, `""` if none), `base_output_per_tick` (`int`), `energy_output` (`int`), `energy_use` (`int`), `upkeep` (`Dictionary` of `resource_id -> int` per 24 ticks), `build_cost` (`Dictionary` of `resource_id -> int`, used in Slice 6), `build_ticks` (`int`, used in Slice 6), `unlocked_by` (`""`).

**Design spec MVP defaults (flagged for post-Slice-8 review by project owner):**
1. `titanium_mine`: `planetary`, `["rocky"]`, extracts `titanium_ore`, `base_output_per_tick: 2`, `energy_output: 0`, `energy_use: 1`, `upkeep: {}`, `build_cost: {"titanium": 20}`, `build_ticks: 12`.
2. `orbital_titanium_rig`: `orbital`, `["asteroid_belt"]`, extracts `titanium_ore`, `base_output_per_tick: 2`, `energy_output: 0`, `energy_use: 1`, `upkeep: {}`, `build_cost: {"titanium": 25}`, `build_ticks: 14`.
3. `tungsten_mine`: `planetary`, `["rocky"]`, extracts `tungsten_ore`, `base_output_per_tick: 2`, `energy_output: 0`, `energy_use: 2`, `upkeep: {}`, `build_cost: {"titanium": 25}`, `build_ticks: 14`.
4. `orbital_tungsten_rig`: `orbital`, `["asteroid_belt"]`, extracts `tungsten_ore`, `base_output_per_tick: 2`, `energy_output: 0`, `energy_use: 2`, `upkeep: {}`, `build_cost: {"titanium": 30}`, `build_ticks: 16`.
5. `uranium_mine`: `planetary`, `["rocky", "icy"]`, extracts `uranium_ore`, `base_output_per_tick: 1`, `energy_output: 0`, `energy_use: 2`, `upkeep: {}`, `build_cost: {"titanium": 30, "tungsten": 10}`, `build_ticks: 16`.
6. `volatiles_harvester`: `orbital`, `["gas_giant", "icy"]`, extracts `volatiles`, `base_output_per_tick: 2`, `energy_output: 0`, `energy_use: 1`, `upkeep: {}`, `build_cost: {"titanium": 20}`, `build_ticks: 12`.
7. `solar_array`: `orbital`, `["rocky", "icy", "gas_giant", "asteroid_belt"]`, extracts `""`, `base_output_per_tick: 0`, `energy_output: 6`, `energy_use: 0`, `upkeep: {}`, `build_cost: {"titanium": 15}`, `build_ticks: 10`.
8. `fission_reactor`: `planetary`, `["rocky", "icy"]`, extracts `""`, `base_output_per_tick: 0`, `energy_output: 20`, `energy_use: 0`, `upkeep: {"uranium": 1}`, `build_cost: {"titanium": 30, "tungsten": 10}`, `build_ticks: 18`.

### 5.3 Slot rules, energy, and upkeep (design spec MVP defaults — flagged for review)
- **Slots on `Planet` (`sim/data/planet.gd`):**
  - `planetary_slots`: `size + 2` for `"rocky"` and `"icy"` planets; `0` for `"gas_giant"` and `"asteroid_belt"`.
  - `orbital_slots`: `size + 1` for all planet types.
  - Defaults computed in `Planet._init()` when not explicitly passed; serialized in `to_dict()`.
- **Building instance (`sim/data/building_instance.gd`):**
  - `class_name BuildingInstance extends RefCounted` with `id: int`, `building_id: String`, `slot_type: String`, `active: bool = true`, `stalled_reason: String = ""`, and `to_dict() -> Dictionary`.
- **Planet state additions (`sim/data/planet.gd`):**
  - `owner_id: int = 0` (`0` unowned, `1` player)
  - `planetary_slots: int`, `orbital_slots: int`
  - `stockpile: Dictionary = {}` (`resource_id -> int`, sorted keys in `to_dict()`)
  - `buildings: Array[BuildingInstance] = []` (serialized in `to_dict()`)
  - `energy_produced: int = 0`, `energy_consumed: int = 0` (serialized in `to_dict()`)
  - Helper methods: `used_slots(slot_type: String) -> int`, `add_stockpile(resource_id: String, amount: int) -> void`, `consume_stockpile(resource_id: String, amount: int) -> bool`, `get_stockpile(resource_id: String) -> int`.
- **Energy & Upkeep (`sim/systems/economy_system.gd`):**
  - Upkeep interval constant: `UPKEEP_INTERVAL_TICKS: int = 24` (1 game day).
  - Each tick on every planet in `_active_planet_ids` (iterated in sorted `planet_id` order for determinism):
    1. **Upkeep check** (when `state.tick > 0 and state.tick % UPKEEP_INTERVAL_TICKS == 0`, or on any building currently stalled for `"missing_upkeep"`): if a building has non-empty `upkeep`, check whether the planet stockpile can pay all upkeep resources; if yes, deduct them and clear `"missing_upkeep"`; if no, mark the building inactive with `stalled_reason = "missing_upkeep"` (emitting `SimEvent.TYPE_BUILDING_STALLED` only on state transition).
    2. **Energy balance**: sum `energy_output` across buildings not stalled by `"missing_upkeep"` -> `planet.energy_produced`; sum `energy_use` across consumer buildings not stalled by `"missing_upkeep"` -> `planet.energy_consumed`.
    3. **Extraction**: if `planet.energy_produced >= planet.energy_consumed`, each extractor building adds `base_output_per_tick * int(planet.deposits.get(extracts_resource, 0))` to `planet.stockpile[extracts_resource]` and clears any `"insufficient_energy"` stall (emitting `SimEvent.TYPE_BUILDING_RESUMED` on recovery). If `planet.energy_produced < planet.energy_consumed`, energy-consuming buildings stall with `stalled_reason = "insufficient_energy"` (emitting `SimEvent.TYPE_BUILDING_STALLED` on transition) and produce `0`.
- **Commands & Events:**
  - `Command.TYPE_PLACE_BUILDING` (`Command.place_building(target_tick, seq, planet_id, building_id)`): validates planet exists, `planet.owner_id == 1`, `building_id` exists in building defs, `planet.planet_type` is in `allowed_planet_types`, free slot of `slot_type` available, and if `extracts_resource != ""` then `planet.deposits.get(extracts_resource, 0) > 0`. On success, adds `BuildingInstance` (using `state.next_building_id`), registers `planet_id` in `_active_planet_ids`, and emits `SimEvent.TYPE_BUILDING_PLACED`. On failure, emits `SimEvent.TYPE_ORDER_REJECTED` with clear reason.
  - Add `WorldState.next_building_id: int = 1` (serialized in `to_dict()`).
  - Add `SimulationEngine.enqueue_place_building(p_target_tick: int, p_planet_id: int, p_building_id: String) -> Command` and `_active_planet_ids: Dictionary` rebuilt in `set_state()`.
  - Add `SimEvent` constants: `TYPE_BUILDING_PLACED`, `TYPE_BUILDING_STALLED`, `TYPE_BUILDING_RESUMED`.

### 5.4 Starter sandbox (`sim/generation/new_game_setup.gd`)
In `NewGameSetup.create_sandbox()`:
- Select the home planet: first planet in `home_system_id` with a `titanium_ore` deposit (falling back to the first planet in `home_system_id`).
- Set `home_planet.owner_id = 1` and seed starter stockpile: `{"titanium": 100, "tungsten": 40, "uranium": 10, "fuel": 80}`.
- Place 1 `solar_array` and 1 matching starter titanium extractor (`titanium_mine` on rocky, `orbital_titanium_rig` on asteroid_belt) on `home_planet` so extraction runs immediately from tick 1.

### 5.5 UI updates (`ui/views/planet_view.gd`, `ui/views/event_log_panel.gd`)
- Update `PlanetView` to display:
  - Owner status (`Owned` / `Unowned`)
  - Slots (`Planetary: used/max | Orbital: used/max`)
  - Energy (`Energy: produced / consumed` + `[BROWNOUT]` if `consumed > produced`)
  - Stockpile (sorted `resource_id: amount`, or `Empty`)
  - Buildings list (`name [slot_type] — Active (+N res/tick)` or `Stalled (reason)`)
  - Keep deposits gated by `deposits_visible` as in Slice 4.
- Format the new `BuildingPlaced`, `BuildingStalled`, and `BuildingResumed` events cleanly in `EventLogPanel`.

### 5.6 Docs updates
- Save this spec as `docs/slices/05-stockpiles-and-extraction.md`.
- Update `docs/ROADMAP.md` (mark Slice 5 `(done)` once verified) and `docs/decisions.md` (record Slice 5 MVP defaults and flag energy, upkeep, and planetary/orbital slot rules as design spec MVP defaults for post-Slice-8 project-owner review).

## 6. Deliverables

- `content/resources.json` (refined resources added, raw resources unchanged) and `content/buildings.json`
- `sim/core/content_loader.gd` (`load_all_resources`, `load_buildings`)
- `sim/data/building_instance.gd` (+ `.uid`), `sim/data/planet.gd`, `sim/core/world_state.gd`, `sim/core/command.gd`, `sim/core/sim_event.gd`, `sim/core/simulation_engine.gd`
- `sim/systems/economy_system.gd` (+ `.uid`) and short update to `sim/systems/README.md`
- `sim/generation/new_game_setup.gd`
- `ui/views/planet_view.gd` and `ui/views/event_log_panel.gd`
- `tests/test_economy_extraction.gd` (written first, failing before implementation)
- `docs/slices/05-stockpiles-and-extraction.md`, `docs/ROADMAP.md`, `docs/decisions.md`

## 7. Verification

- Show `tests/test_economy_extraction.gd` fails before implementation.
- `tests/test_economy_extraction.gd` verifies:
  1. `ContentLoader.load_all_resources()` returns all 8 resources and `load_buildings()` validates all 8 buildings.
  2. `PlaceBuilding` enforces ownership, `allowed_planet_types`, split planetary/orbital slot limits, and deposit requirement (emitting `OrderRejected` on violations).
  3. Extraction scales with deposit richness (`base_output_per_tick * richness`) and grows the planet stockpile deterministically over ticks.
  4. Energy deficit stalls energy-consuming extractors (`BuildingStalled` once, zero output) and adding a `solar_array` resumes them (`BuildingResumed`).
  5. Daily upkeep (`fission_reactor` consuming `1 uranium` every 24 ticks) deducts from stockpile and stalls cleanly on `"missing_upkeep"` when uranium runs out.
  6. Per-tick scale check: 2,000-system galaxy with 2 active planets runs 1,000 ticks well within budget (proving no full-galaxy planet scan).
  7. `PlanetView` displays non-zero stockpile and building lines after stepping ticks in headless UI check.
- `./tests/check.sh` exits `0` with `All checks passed.` and zero `SCRIPT ERROR`s.

## 8. Out of scope

Refining/production chain recipes and construction queues (Slice 6), automatic hauling (Slice 6b), shipyards and fuel burn (Slice 7/7b), exploration/fog of war (Slice 8), deposit depletion (deferred), and currency/population.

## 9. Learning walkthrough

Explain briefly in plain English why `refined_resources` lives alongside `resources` without disturbing Slice 2's galaxy seeds, how `_active_planet_ids` keeps a 2,000-system economy fast, and why energy is checked instantaneously while upkeep runs on a 24-tick (daily) cadence.

Then give the project owner one small scratch-copy exercise: in a scratch copy of `content/buildings.json`, raise `titanium_mine`'s `energy_use` above `solar_array`'s `energy_output` (e.g., to `10`), predict what happens to the starter home planet's stockpile and event log on tick 1, and verify.
