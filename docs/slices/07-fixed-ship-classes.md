# Slice 7: Fixed Ship Classes

## 1. Task and context

Slice 6b proved automatic hauling with pre-placed `TEST-hauler` fleets. Per `docs/ROADMAP.md`, the interactive component designer is deferred until after the MVP; in its place, Slice 7 introduces data-driven fixed test ship classes (`TEST-scout`, `TEST-hauler`, `TEST-outpost`, `TEST-colony`) with resource costs, cargo capacity, fuel capacity, fuel burn per jump, and computed jump range, visible in the UI.

## 2. Before writing code

- Read `AGENTS.md`, `docs/ROADMAP.md`, and `docs/decisions.md`.
- Write acceptance tests (`tests/test_ship_classes.gd`) before writing the implementation, and confirm they fail before implementation.
- Preserve all Slice 1–6b tests unchanged (if any Slice 5/6/6b test has a brittle exact-count check, keep every original assertion intact).

## 3. Objective

Deliver data-driven fixed ship classes so that:
1. `content/ship_classes.json` defines the four MVP test classes (`TEST-scout`, `TEST-hauler`, `TEST-outpost`, `TEST-colony`) and loads via `ContentLoader.load_ship_classes()`.
2. `ShipDesign` carries `class_id`, `role`, `cargo_capacity`, `fuel_capacity`, `fuel_burn_per_jump`, `build_cost`, `build_ticks`, and `unlocked_by`, plus a `max_jumps() -> int` helper and `ShipDesign.from_class_def(design_id, def)`.
3. `NewGameSetup` registers all four test ship classes into `WorldState.ship_designs` deterministically.
4. The UI exposes a Ship Classes view/panel showing each class's role, build cost, build time, cargo capacity, fuel tank, fuel burn per jump, and maximum jump range.
5. `./tests/check.sh` exits `0` with `All checks passed.` and zero `SCRIPT ERROR`s.

## 4. Rules that apply

- **Strict `sim/` vs. `ui/` boundary:** All sim classes extend `RefCounted` or `Resource` and implement `to_dict() -> Dictionary`.
- **Backwards compatibility:** Default `ShipDesign` fields (`fuel_capacity = 0`, `fuel_burn_per_jump = 0`, etc.) preserve all Slice 1–6b tests and callers.
- **Public repository hygiene:** No personal names, internal metadata, or secrets in code, docs, commits, or PR descriptions.

## 5. Scope and data

### 5.1 `content/ship_classes.json` (design spec MVP defaults — flagged for post-Slice-8 project-owner review)
Loaded by `ContentLoader.load_ship_classes(path: String = SHIP_CLASSES_PATH) -> Dictionary` (keyed by `id`). Validate required fields: `id` (non-empty string, unique), `name` (non-empty string), `role` (`"scout"`, `"hauler"`, `"outpost"`, or `"colony"`), `max_hull` (number > 0), `speed` (number > 0), `cargo_capacity` (int >= 0), `fuel_capacity` (int >= 1), `fuel_burn_per_jump` (int >= 1), `build_cost` (dict of valid resource ids -> int >= 1, non-empty), `build_ticks` (int >= 1), `unlocked_by` (string).

1. `TEST-scout`: `name: "TEST-scout"`, `role: "scout"`, `max_hull: 60`, `speed: 1.5`, `cargo_capacity: 0`, `fuel_capacity: 40`, `fuel_burn_per_jump: 5`, `build_cost: {"titanium": 20, "tungsten": 8, "hull_parts": 1}`, `build_ticks: 10`, `unlocked_by: ""` (range: 8 jumps).
2. `TEST-hauler`: `name: "TEST-hauler"`, `role: "hauler"`, `max_hull: 100`, `speed: 1.0`, `cargo_capacity: 50`, `fuel_capacity: 48`, `fuel_burn_per_jump: 8`, `build_cost: {"titanium": 30, "tungsten": 10, "hull_parts": 2}`, `build_ticks: 14`, `unlocked_by: ""` (range: 6 jumps).
3. `TEST-outpost`: `name: "TEST-outpost"`, `role: "outpost"`, `max_hull: 120`, `speed: 0.9`, `cargo_capacity: 20`, `fuel_capacity: 40`, `fuel_burn_per_jump: 10`, `build_cost: {"titanium": 40, "tungsten": 15, "hull_parts": 3}`, `build_ticks: 18`, `unlocked_by: ""` (range: 4 jumps).
4. `TEST-colony`: `name: "TEST-colony"`, `role: "colony"`, `max_hull: 180`, `speed: 0.8`, `cargo_capacity: 40`, `fuel_capacity: 45`, `fuel_burn_per_jump: 15`, `build_cost: {"titanium": 60, "tungsten": 25, "hull_parts": 5}`, `build_ticks: 24`, `unlocked_by: ""` (range: 3 jumps).

### 5.2 `ShipDesign` & `NewGameSetup`
- Update `sim/data/ship_design.gd`:
  - Fields (with backwards-compatible defaults): `class_id: String = ""`, `role: String = ""`, `cargo_capacity: int = 0`, `fuel_capacity: int = 0`, `fuel_burn_per_jump: int = 0`, `build_cost: Dictionary = {}`, `build_ticks: int = 0`, `unlocked_by: String = ""`.
  - `max_jumps() -> int`: returns `int(fuel_capacity / fuel_burn_per_jump)` if `fuel_burn_per_jump > 0` else `0`.
  - `static func from_class_def(p_id: int, def: Dictionary) -> ShipDesign`.
  - Include all new fields in `to_dict()` with sorted `build_cost` keys.
- Update `sim/generation/new_game_setup.gd`:
  - Add `static func register_test_ship_classes(state: WorldState) -> Dictionary` (returns `class_id -> design_id`) and call it during `create_default_game()` so all four `TEST-*` classes exist in `state.ship_designs` from tick 0.

### 5.3 UI & Docs
- Add `ui/views/ship_classes_view.gd` (a `VBoxContainer` displaying all registered `ShipDesign`s with role, cost, build ticks, cargo, fuel capacity, burn/jump, and jump range) and wire a `Ship Classes` view button into `ui/main.gd`.
- Save this spec as `docs/slices/07-fixed-ship-classes.md`, mark Slice 7 `(done)` in `docs/ROADMAP.md`, and record Slice 7 MVP defaults in `docs/decisions.md`.

## 6. Deliverables

- `content/ship_classes.json`
- `sim/core/content_loader.gd`, `sim/data/ship_design.gd`, `sim/generation/new_game_setup.gd`
- `ui/views/ship_classes_view.gd`, `ui/main.gd`
- `tests/test_ship_classes.gd` (written first, failing before implementation)
- `docs/slices/07-fixed-ship-classes.md`, `docs/ROADMAP.md`, `docs/decisions.md`

## 7. Verification

- Show `tests/test_ship_classes.gd` fails before implementation.
- `tests/test_ship_classes.gd` verifies:
  1. `ContentLoader.load_ship_classes()` loads all 4 `TEST-*` classes and rejects malformed JSON (unknown role, unknown cost resource, zero fuel burn/capacity, empty cost).
  2. `ShipDesign.from_class_def()` and `max_jumps()` return exact expected ranges (8, 6, 4, 3) and deterministic `to_dict()`.
  3. `NewGameSetup.create_default_game()` registers all 4 classes deterministically.
  4. `ShipClassesView` renders cost and range for each class cleanly.
- `./tests/check.sh` exits `0` with `All checks passed.` and zero `SCRIPT ERROR`s.

## 8. Out of scope

Shipyards and building ships (Slice 7b), fuel burn on jumps and refuelling (Slice 7b), exploration/fog of war (Slice 8), component designer (post-MVP), and colonization (Slice 10).

## 9. Learning walkthrough

Explain briefly in plain English why fixed `TEST-<role>` classes live in `content/ship_classes.json` rather than hard-coded in GDScript, and how `max_jumps()` derives range from `fuel_capacity / fuel_burn_per_jump` so future component designs can plug into the same `ShipDesign` fields.

Then give the project owner one small scratch-copy exercise: in a scratch copy of `content/ship_classes.json`, adjust `TEST-scout`'s `fuel_capacity` from `40` to `50`, predict its new jump range, and verify via `tests/test_ship_classes.gd` or the Ship Classes view.

### Walkthrough

The fixed `TEST-<role>` classes are stored in `content/ship_classes.json` so their costs, cargo space, and fuel values can be adjusted without changing simulation code. `ContentLoader` checks these values when loading the file, and `ShipDesign.from_class_def()` turns each definition into a design used by the game.

`max_jumps()` divides `fuel_capacity` by `fuel_burn_per_jump` and keeps only whole jumps. For example, a scout with 40 fuel that uses 5 fuel per jump can make 8 jumps. A design with no positive fuel burn returns 0. Future component designs can set the same `ShipDesign` fields and reuse this calculation.

### Scratch-copy exercise

Copy `content/ship_classes.json` to a scratch location and change `TEST-scout`'s `fuel_capacity` from `40` to `50`. The predicted range is `50 / 5 = 10` jumps. Load the scratch copy with `ContentLoader.load_ship_classes(path)`, create a design with `ShipDesign.from_class_def()`, and refresh `ShipClassesView` with a world containing that design. The view should show `Range: 10 jumps`. A scratch copy of the acceptance test can make the same assertion by registering the modified design directly.
