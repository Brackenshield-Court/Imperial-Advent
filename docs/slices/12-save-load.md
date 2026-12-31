# Slice 12 Design Spec: Save and Load

**Target Repo:** public repository (no personal names or project metadata)
**Baseline:** `main` after PR #16 (Slice 11, including its review fixes)

## 1. Objective
Full save and load built on the existing `to_dict()` tree. **Done when** a game saved at tick N and loaded continues *bit-identically* to the unsaved game: same `WorldState.to_dict()` (after canonical JSON) at every later tick, same event log, same RNG heartbeat rolls.

## 2. Format
- One JSON document, UTF-8, written with `JSON.stringify(dict, "", true)` (sorted keys).
- Envelope:
  ```json
  {"format": "imperial-advent-save", "schema_version": 1, "game_version": "<ProjectSettings application/config/version or 'dev'>", "saved_tick": N, "world": { ...WorldState.to_dict()... }}
  ```
- `schema_version` starts at `1`. Add `SaveSystem.CURRENT_SCHEMA_VERSION = 1` and a `_migrate(dict, from_version) -> Dictionary` hook that is a no-op today (reject versions > current with a clear error; versions < current pass through the migration chain).

## 3. Known JSON pitfalls (must be handled, each with a test)
1. **64-bit integers lose precision as JSON numbers.** `rng.state`, `seed`, `last_heartbeat_roll` and any hash-like int must be serialized as **strings** in the save envelope (or the whole `world.rng_state` written as a decimal string) and parsed back with `String.to_int()`. Verify: after load, the next 1,000 heartbeat rolls match the unsaved run.
2. **All JSON numbers parse as `float`.** Every `from_dict` must coerce with `int()` for integer fields (ids, ticks, amounts, counts, slots, levels) and `float()` only for true floats (`max_hull`, `speed`, positions).
3. **Dictionary keys become strings.** Registries keyed by int (`systems`, `planets`, `fleets`, `ships`, `ship_designs`, `lanes`, `system_knowledge`) must convert keys back with `int(key)`. Resource-keyed dicts (`stockpile`, `stock_targets`, `stock_keep`, `stock_max_jumps`, `stock_priorities`, `deposits`, `cargo`, `build_cost`, `target_composition`) stay string-keyed with int values.
4. **Typed arrays.** `Array[int]` fields (`ship_ids`, `planet_ids`, `lane_ids`) and `Array[Dictionary]` (`remaining_route`) must be rebuilt as typed arrays, not assigned from untyped `Array`.
5. **Vector2 positions** (`StarSystem.position`) serialize as `{"x":..,"y":..}` or `[x, y]`; pick one, document it, and round-trip it.
6. **Property setters with side effects.** `Planet.planet_type` has a setter that calls `_sync_default_slots()`. `Planet.from_dict` must restore `custom_planetary_slots` / `custom_orbital_slots` and the stored slot counts *after* setting `planet_type`, so loaded slot counts are exactly the saved ones.

## 4. Code shape
- Add `static func from_dict(d: Dictionary) -> T` to every class that has `to_dict()`: `WorldState`, `StarSystem`, `Lane`, `Planet`, `BuildingInstance`, `ConstructionItem`, `ShipConstructionItem`, `ShipDesign`, `Ship`, `Fleet`, `Command`, `SimEvent`.
- New `sim/core/save_system.gd` (`class_name SaveSystem`, pure sim, no UI):
  - `static func serialize(state: WorldState) -> String`
  - `static func deserialize(text: String) -> Dictionary` returning `{"ok": bool, "state": WorldState, "error": String}`; never crashes on bad input (invalid JSON, wrong `format`, future `schema_version`, missing required keys) and never partially mutates a live game.
  - `static func save_to_file(state, path) -> Error` / `load_from_file(path) -> Dictionary` using `FileAccess` under `user://saves/`.
- Derived engine indexes are **not** saved. After load, `SimulationEngine.set_state(loaded)` must rebuild every index (`_active_fleet_ids`, `_idle_fleet_ids`, `_active_planet_ids`, `_owned_planet_ids`, `_auto_hauler_fleet_ids`, `_surveying_fleet_ids`, `_auto_reinforce_fleet_ids`, `_reinforcing_fleet_ids`, route cache). Add a test that compares indexes rebuilt from a loaded state against the live engine's indexes at the same tick.
- System `to_dict()` stubs that return `{}` or constants stay out of the save (they hold no state).
- `event_log`: save it in full for the MVP. Add a comment noting post-MVP truncation.

## 5. UI
- `ui/main.gd`: **Save** and **Load** buttons (quick-save to `user://saves/quicksave.json`) plus a simple list of `.json` files in `user://saves/` to load from. Show a clear error label on failure; a failed load leaves the current game untouched.
- `Debug: Reveal Galaxy` stays a UI setting, not saved state.

## 6. Verification
1. **Round-trip identity:** for seeds 1–5, `create_default_game` → run 50 ticks with a scripted mix of commands (move, build, recipe switch, stock targets with keep and max_jumps, refuel reserve, auto-haul, survey, colonize, shipyard upgrade, fleet template + auto-reinforce, merge, pause/demolish) → save → load → `canonical(to_dict(loaded)) == canonical(to_dict(original))`.
2. **Continuation identity (the done-gate):** from that save point, run original and loaded engines 300 more ticks in lockstep with the same command script; assert identical `to_dict()` at ticks +1, +10, +100, +300 and identical event logs. Include at least one save taken *mid-jump*, *mid-haul (dropoff phase)*, *mid-survey*, *mid-recipe-cycle*, and *with queued commands in `command_queue`*.
3. **RNG:** heartbeat rolls after load match the unsaved run for 1,000 ticks (catches pitfall 1).
4. **Robustness:** invalid JSON, wrong `format`, `schema_version` 999, missing `world`, and a truncated file each return `ok=false` with a readable error and leave the running game unchanged.
5. **Scale:** save + load of a 2,000-system game finishes under 2,000 ms combined (print the timing).
6. **UI smoke:** Save then Load through `ui/main.gd` headless restores the same tick and planet view.
7. **Hygiene:** `tests/check.sh` exit 0, 0 `SCRIPT ERROR`s, gitleaks + identifier sweep clean. Save files are written only under `user://`, never into the repo; add `saves/` and `*.save.json` to `.gitignore` as a guard.

## 7. Out of scope
Autosave, multiple named slots with metadata/screenshots, cloud saves, save compression, and save-file migration beyond the empty `_migrate` hook.
