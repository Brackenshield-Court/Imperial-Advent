# Slice 6: Production Chains and Construction

## 1. Task and context

Slice 5 delivered per-planet stockpiles, split planetary/orbital slots, richness-scaled extraction, instantaneous planetary energy, daily upkeep, and `_active_planet_ids` tracking.

Slice 6 adds data-defined multi-input/multi-output production recipes (with refining consuming energy, never fuel) and a per-planet construction queue paid from local stockpiles that respects planetary and orbital slots, wired into Planet View so the player can build facilities and run a two-step production chain.

## 2. Before writing code

- Read `AGENTS.md`, `docs/ROADMAP.md`, and `docs/decisions.md`.
- Write acceptance tests (`tests/test_production_and_construction.gd`) before writing the implementation, and confirm they fail before implementation.
- Preserve all Slice 1–5 tests unchanged.

## 3. Objective

Deliver data-driven recipes and planetary construction queues so that:
1. Recipes live in `content/recipes.json` (supporting arbitrary multi-input and multi-output dictionaries) and load via `ContentLoader.load_recipes()`.
2. Three production buildings (`ore_refinery`, `fuel_synthesizer`, `component_factory`) and one two-step intermediate resource (`hull_parts`) are added to `content/buildings.json` and `content/resources.json`.
3. `Planet` holds a `construction_queue` (`Array[ConstructionItem]`) that reserves slots on queue, pays `build_cost` from local stockpile via `Command.TYPE_QUEUE_BUILDING`, ticks the front item to completion, and instantiates the finished `BuildingInstance`.
4. Production buildings run their assigned recipe (changeable via `Command.TYPE_SET_BUILDING_RECIPE`), consuming energy and inputs, producing outputs after `recipe.ticks`, and stalling cleanly (`"missing_inputs"`, `"insufficient_energy"`, or `"missing_upkeep"`) without double-charging inputs.
5. `PlanetView` displays the construction queue, lets the player queue valid buildings, and lets the player inspect/change recipes on production buildings.
6. `./tests/check.sh` exits `0` with `All checks passed.` and zero `SCRIPT ERROR`s.

## 4. Rules that apply

- **Strict `sim/` vs. `ui/` boundary:** All new sim classes extend `RefCounted` or `Resource` and implement `to_dict() -> Dictionary`.
- **Commands only:** Queueing construction and switching recipes go exclusively through `SimulationEngine` commands (`QueueBuilding`, `SetBuildingRecipe`).
- **Scale with activity:** Planets with non-empty `construction_queue` or `buildings` belong to `_active_planet_ids`; `EconomySystem.step()` visits only `_active_planet_ids` in sorted order.
- **Refining uses energy, never fuel:** Per `docs/decisions.md`, refineries consume planetary energy only; fuel is reserved for ship jumps (Slice 7b).
- **Public repository hygiene:** No personal names, internal metadata, or secrets in code, docs, commits, or PR descriptions.

## 5. Scope and data

### 5.1 Resources & Recipes (`content/resources.json`, `content/recipes.json`)
- In `content/resources.json`: keep `"resources"` (raw deposits) untouched for Slice 2 determinism; add `{"id": "hull_parts", "name": "Hull Parts", "unlocked_by": ""}` to `"refined_resources"`.
- Add `content/recipes.json` loaded via `ContentLoader.load_recipes(path: String = RECIPES_PATH) -> Dictionary` (keyed by `id`), validating `id`, `name`, `building_id`, `inputs` (dict `res_id -> int >= 1`), `outputs` (dict `res_id -> int >= 1`), `ticks` (`int >= 1`), `unlocked_by`.

**design spec MVP default recipes (flagged for post-Slice-8 project-owner review):**
1. `refine_titanium`: `building_id: "ore_refinery"`, `inputs: {"titanium_ore": 4}`, `outputs: {"titanium": 2}`, `ticks: 2`, `unlocked_by: ""`
2. `refine_tungsten`: `building_id: "ore_refinery"`, `inputs: {"tungsten_ore": 4}`, `outputs: {"tungsten": 2}`, `ticks: 2`, `unlocked_by: ""`
3. `refine_uranium`: `building_id: "ore_refinery"`, `inputs: {"uranium_ore": 4}`, `outputs: {"uranium": 1}`, `ticks: 4`, `unlocked_by: ""`
4. `refine_fuel`: `building_id: "fuel_synthesizer"`, `inputs: {"volatiles": 4}`, `outputs: {"fuel": 4}`, `ticks: 2`, `unlocked_by: ""`
5. `fabricate_hull_parts`: `building_id: "component_factory"`, `inputs: {"titanium": 4, "tungsten": 2}`, `outputs: {"hull_parts": 1}`, `ticks: 4`, `unlocked_by: ""`

### 5.2 Production buildings (`content/buildings.json`)
Add optional `"default_recipe_id"` (default `""`) to `ContentLoader.load_buildings()` and add three production buildings (design spec MVP defaults, flagged for post-Slice-8 review):
1. `ore_refinery` ("Ore Refinery"): `slot_type: "planetary"`, `allowed_planet_types: ["rocky", "icy"]`, `extracts_resource: ""`, `base_output_per_tick: 0`, `energy_output: 0`, `energy_use: 3`, `upkeep: {}`, `build_cost: {"titanium": 30}`, `build_ticks: 12`, `default_recipe_id: "refine_titanium"`, `unlocked_by: ""`.
2. `fuel_synthesizer` ("Fuel Synthesizer"): `slot_type: "orbital"`, `allowed_planet_types: ["rocky", "icy", "gas_giant", "asteroid_belt"]`, `extracts_resource: ""`, `base_output_per_tick: 0`, `energy_output: 0`, `energy_use: 2`, `upkeep: {}`, `build_cost: {"titanium": 25}`, `build_ticks: 12`, `default_recipe_id: "refine_fuel"`, `unlocked_by: ""`.
3. `component_factory` ("Component Factory"): `slot_type: "planetary"`, `allowed_planet_types: ["rocky", "icy"]`, `extracts_resource: ""`, `base_output_per_tick: 0`, `energy_output: 0`, `energy_use: 4`, `upkeep: {}`, `build_cost: {"titanium": 40, "tungsten": 15}`, `build_ticks: 16`, `default_recipe_id: "fabricate_hull_parts"`, `unlocked_by: ""`.

### 5.3 Data model additions (`sim/data/`)
- New `sim/data/construction_item.gd` (`class_name ConstructionItem extends RefCounted`):
  - `id: int`, `building_id: String`, `slot_type: String`, `ticks_remaining: int`, `total_ticks: int`, `to_dict() -> Dictionary`.
- Update `sim/data/building_instance.gd` (with defaults for backwards compatibility):
  - `recipe_id: String = ""`
  - `production_progress: int = 0`
  - `inputs_reserved: bool = false`
  - Include all three in `to_dict()`.
- Update `sim/data/planet.gd`:
  - `construction_queue: Array[ConstructionItem] = []` (serialized in `to_dict()`).
  - `used_slots(slot_type: String) -> int` counts both `buildings` AND `construction_queue` items of that `slot_type` so queued projects reserve their slots immediately.
- Update `sim/core/world_state.gd`:
  - `next_construction_id: int = 1` (serialized in `to_dict()`).

### 5.4 Commands, Events, and `EconomySystem.step()`
- Commands (`sim/core/command.gd` & `SimulationEngine`):
  - `Command.TYPE_QUEUE_BUILDING` (`engine.enqueue_queue_building(target_tick, planet_id, building_id)`): validates owned planet, known `building_id`, `planet_type` allowed, free slot of `slot_type`, deposit present if extractor, and stockpile covers every resource in `build_cost`. Deducts `build_cost`, appends `ConstructionItem`, marks `planet_id` active, emits `SimEvent.TYPE_CONSTRUCTION_QUEUED`. Otherwise emits `SimEvent.TYPE_ORDER_REJECTED`.
  - `Command.TYPE_SET_BUILDING_RECIPE` (`engine.enqueue_set_building_recipe(target_tick, planet_id, building_instance_id, recipe_id)`): validates owned planet, building exists, recipe exists and `recipe["building_id"] == building.building_id`. Updates `recipe_id`, resets `production_progress = 0` and `inputs_reserved = false`, clears `"missing_inputs"` stall, emits `SimEvent.TYPE_RECIPE_CHANGED`.
- Events (`sim/core/sim_event.gd`):
  - `TYPE_CONSTRUCTION_QUEUED`, `TYPE_CONSTRUCTION_COMPLETED`, `TYPE_RECIPE_CHANGED`.
- `EconomySystem.step()` additions on each active planet (sorted `planet_id`):
  1. **Construction queue tick**: if `planet.construction_queue` is non-empty, decrement `construction_queue[0].ticks_remaining` by 1. When `<= 0`, pop it, create `BuildingInstance` (initializing `recipe_id` from `default_recipe_id`), append to `planet.buildings`, and emit `SimEvent.TYPE_CONSTRUCTION_COMPLETED`.
  2. **Upkeep & energy balance**: same as Slice 5 (including `ore_refinery`, `fuel_synthesizer`, `component_factory` `energy_use`).
  3. **Extraction & Production**: when `planet.energy_produced >= planet.energy_consumed`:
     - Extractors produce as in Slice 5.
     - Production buildings with a valid `recipe_id` (and not stalled by `"missing_upkeep"`):
       - If `not inputs_reserved`: check whether `planet.stockpile` has all `recipe["inputs"]`. If yes, deduct inputs, set `inputs_reserved = true`, `production_progress = 0`, clear any `"missing_inputs"` stall (emitting `BuildingResumed` if previously stalled). If no, mark inactive with `stalled_reason = "missing_inputs"` (emitting `BuildingStalled` on transition only).
       - If `inputs_reserved`: increment `production_progress += 1`. When `production_progress >= recipe["ticks"]`, add all `recipe["outputs"]` to `planet.stockpile`, reset `production_progress = 0` and `inputs_reserved = false`.
     - If `planet.energy_produced < planet.energy_consumed`: stall energy-using buildings with `"insufficient_energy"` without losing `inputs_reserved` or `production_progress`.

### 5.5 UI & Docs updates
- `ui/views/planet_view.gd` + `ui/main.gd`:
  - Show Construction Queue list on owned planets.
  - Add a `Queue Building` selector (`OptionButton` listing valid buildings for the planet type with cost + slot type) and `Build` button that dispatches `engine.enqueue_queue_building(state.tick, planet.id, building_id)`.
  - For production buildings, display current recipe + progress (`refine_titanium 1/2t`) and allow switching recipes via a compact selector (`engine.enqueue_set_building_recipe(...)`).
- `ui/views/event_log_panel.gd`: format `ConstructionQueued`, `ConstructionCompleted`, and `RecipeChanged`.
- Save this spec as `docs/slices/06-production-chains-and-construction.md`, mark Slice 6 `(done)` in `docs/ROADMAP.md`, and record Slice 6 design spec MVP defaults in `docs/decisions.md`.

## 6. Deliverables

- `content/resources.json`, `content/buildings.json`, `content/recipes.json`
- `sim/core/content_loader.gd`, `sim/data/construction_item.gd` (+ `.uid`), `sim/data/building_instance.gd`, `sim/data/planet.gd`, `sim/core/world_state.gd`, `sim/core/command.gd`, `sim/core/sim_event.gd`, `sim/core/simulation_engine.gd`, `sim/systems/economy_system.gd`, `sim/systems/README.md`
- `ui/views/planet_view.gd`, `ui/views/event_log_panel.gd`, `ui/main.gd`
- `tests/test_production_and_construction.gd` (written first, failing before implementation)
- `docs/slices/06-production-chains-and-construction.md`, `docs/ROADMAP.md`, `docs/decisions.md`

## 7. Verification

- Show `tests/test_production_and_construction.gd` fails before implementation.
- `tests/test_production_and_construction.gd` verifies:
  1. `ContentLoader.load_recipes()` validates all 5 recipes and rejects malformed ones.
  2. `QueueBuilding` deducts `build_cost`, reserves planetary/orbital slots immediately (rejecting over-slot queues), rejects insufficient stockpile (`OrderRejected`), ticks down, and spawns the finished building with `ConstructionCompleted`.
  3. Two-step production chain: `titanium_mine` + `tungsten_mine` -> `ore_refinery` (`refine_titanium` / `refine_tungsten`) -> `component_factory` (`fabricate_hull_parts`) produces `hull_parts` end-to-end.
  4. Missing input stalls cleanly (`BuildingStalled` `"missing_inputs"`, emitted once) and resumes automatically (`BuildingResumed`) when inputs arrive.
  5. Energy brownout mid-cycle pauses production without losing `inputs_reserved` or `production_progress` and resumes cleanly when power is restored.
  6. `SetBuildingRecipe` switches `ore_refinery` from `refine_titanium` to `refine_tungsten` via command and rejects mismatched `building_id`.
- `./tests/check.sh` exits `0` with `All checks passed.` and zero `SCRIPT ERROR`s.

## 8. Out of scope

Automatic hauling (Slice 6b), fixed ship classes and shipyards (Slices 7 & 7b), fuel burn on jumps (Slice 7b), exploration/fog of war (Slice 8), cancellation/refund of queued construction, and currency/population.

## 9. Learning walkthrough

Explain briefly in plain English why construction queues reserve slots at queue time rather than completion time, why `inputs_reserved` prevents double-charging during a brownout, and how multi-input recipes stay data-driven without hard-coding specific chains in GDScript.

Then give the project owner one small scratch-copy exercise: in a scratch copy of `content/recipes.json`, add a new recipe for `component_factory` (e.g., `fabricate_fuel_cells` taking `titanium` + `fuel`), predict whether any GDScript file needs to change for `EconomySystem` to run it, and verify.

### Walkthrough

Construction reserves a slot when the player queues a building because the player pays at that moment. If slots were reserved only on completion, the player could pay for more buildings than the planet can hold, and a later building would have nowhere to go. When construction finishes, the queued item becomes a building and keeps the same slot.

At the start of a production cycle, the building deducts all required inputs once and sets `inputs_reserved`. Later ticks, including ticks after a brownout, continue that cycle without deducting the inputs again. The flag clears when the cycle produces its outputs, allowing the next cycle to begin.

Each recipe in `content/recipes.json` lists any number of input resources and output resources. `EconomySystem` reads those dictionaries, so linking several buildings only requires one building's output to be another's input. Adding a compatible recipe requires a change to the JSON file only.

### Scratch-copy exercise

Copy `content/recipes.json` to a scratch file and add:

```json
{"id":"fabricate_fuel_cells","name":"Fabricate Fuel Cells","building_id":"component_factory","inputs":{"titanium":2,"fuel":2},"outputs":{"hull_parts":1},"ticks":3,"unlocked_by":""}
```

Load the scratch copy with `ContentLoader.load_recipes(path)` to confirm that it validates. Prediction: `EconomySystem` needs no GDScript change. To verify, add the same recipe to `content/recipes.json` in a disposable working copy, switch a component factory to `fabricate_fuel_cells`, and provide titanium, fuel, and energy. The factory should consume those inputs and produce one hull part after three ticks.
