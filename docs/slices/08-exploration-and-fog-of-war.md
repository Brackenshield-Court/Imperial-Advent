# Slice 8: Exploration and Fog of War

## 1. Task and context

Slices 1–7b built the galaxy, movement, text UI, economy, production chains, hauling prototype, fixed ship classes, shipyards, and fuel/refuelling. Until now, the UI used a temporary reveal projection (`Debug: Reveal Galaxy`). Slice 8 moves empire knowledge into `sim/` (`unknown`, `known`, `explored`, `surveyed`), adds scout/survey orders and starting scout + home-system visibility, and gates Galaxy, System, and Planet views on what the empire actually knows.

## 2. Before writing code

- Read `AGENTS.md`, `docs/ROADMAP.md`, and `docs/decisions.md`.
- Write acceptance tests (`tests/test_exploration_and_fog.gd`) before writing the implementation, and confirm they fail before implementation.
- Preserve all Slice 1–7b tests unchanged.

## 3. Objective

Deliver empire knowledge, fog of war, and scouting/surveying so that:
1. `WorldState` stores `system_knowledge: Dictionary` (`system_id -> "unknown" | "known" | "explored" | "surveyed"`), serialized deterministically in `to_dict()`, with helper `get_system_knowledge(system_id) -> String`.
2. `NewGameSetup.create_default_game()` starts with the home system `"surveyed"`, its direct lane neighbors `"known"`, all other systems `"unknown"`, and one free `TEST-scout` fleet (`"1st Scout Flotilla"`, full fuel) in the home system.
3. Arriving in a system via `FleetArrived` upgrades that system to at least `"explored"` and all its direct lane neighbors to at least `"known"`, emitting `SystemDiscovered` / `SystemExplored` on transitions.
4. `Command.TYPE_SURVEY_SYSTEM` orders an idle fleet containing a `role == "scout"` ship to survey its current system over `SURVEY_TICKS = 4` ticks (design spec MVP default), upgrading the system to `"surveyed"`, revealing planet deposits, and emitting `SystemSurveyed`.
5. The UI reads `state.get_system_knowledge(system_id)` (with `Debug: Reveal Galaxy` still available as a debug override, kept defaulted to `true` per project-owner testing preference and clearly documented for pre-launch disable) so with Debug Reveal OFF, GalaxyView hides `"unknown"` systems, SystemView hides planets in `"known"` systems, and PlanetView hides deposits until `"surveyed"`.
6. `./tests/check.sh` exits `0` with `All checks passed.` and zero `SCRIPT ERROR`s.

## 4. Rules that apply

- **Knowledge lives in `sim/`:** No `explored` or `known` flags on `StarSystem` itself (Slice 2 galaxy generation remains untouched and deterministic); empire knowledge lives in `WorldState.system_knowledge` and is updated only by `ExplorationSystem`.
- **Commands only:** Starting a survey goes through `Command.TYPE_SURVEY_SYSTEM`.
- **Scale with activity:** `SimulationEngine` tracks `_surveying_fleet_ids`; `ExplorationSystem.step()` iterates only over active surveying fleets, never all galaxy systems.
- **Public repository hygiene:** No personal names, internal metadata, or secrets in code, docs, commits, or PR descriptions.

## 5. Scope and data

### 5.1 Knowledge levels & `WorldState`
- Constants in `sim/systems/exploration_system.gd` (`class_name ExplorationSystem extends RefCounted`):
  - `KNOWLEDGE_UNKNOWN = "unknown"` (rank 0)
  - `KNOWLEDGE_KNOWN = "known"` (rank 1)
  - `KNOWLEDGE_EXPLORED = "explored"` (rank 2)
  - `KNOWLEDGE_SURVEYED = "surveyed"` (rank 3)
  - `SURVEY_TICKS = 4` (design spec MVP default — flagged for post-Slice-8 project-owner review).
- `WorldState`:
  - `system_knowledge: Dictionary = {}` (`int -> String`).
  - `get_system_knowledge(system_id: int) -> String`: returns `str(system_knowledge.get(system_id, "unknown"))`.
  - Serialized in `to_dict()` with sorted integer keys.
- `Fleet`:
  - `survey_ticks_remaining: int = 0` (serialized in `to_dict()`).

### 5.2 `ExplorationSystem`, Commands & Events
- Events (`sim/core/sim_event.gd`):
  - `TYPE_SYSTEM_DISCOVERED`, `TYPE_SYSTEM_EXPLORED`, `TYPE_SURVEY_STARTED`, `TYPE_SYSTEM_SURVEYED`.
- Command (`sim/core/command.gd`, `SimulationEngine`):
  - `Command.TYPE_SURVEY_SYSTEM` (`engine.enqueue_survey_system(target_tick, fleet_id)`): validates fleet exists, is not `in_transit`, is not already surveying, contains at least one ship whose `ShipDesign.role == "scout"`, and its current system's knowledge is `< "surveyed"`. Sets `fleet.survey_ticks_remaining = SURVEY_TICKS`, adds `fleet.id` to `_surveying_fleet_ids`, emits `SimEvent.TYPE_SURVEY_STARTED`. Otherwise emits `SimEvent.TYPE_ORDER_REJECTED`.
  - If `MoveFleet` is accepted for a fleet that is currently surveying (`survey_ticks_remaining > 0`), cancel the survey cleanly (`survey_ticks_remaining = 0`, erase from `_surveying_fleet_ids`).
- Passive discovery on arrival:
  - Whenever `MovementSystem.step()` emits `FleetArrived` for a system, `ExplorationSystem.on_fleet_arrived(state, system_id, events)` upgrades `system_id` to at least `"explored"` (emitting `SystemExplored` if newly explored) and upgrades every neighbor connected by a lane to at least `"known"` (emitting `SystemDiscovered` for each newly discovered neighbor, in sorted neighbor ID order).
- Active survey tick (`ExplorationSystem.step(state, surveying_fleet_ids)`):
  - For each `fleet_id` in sorted `surveying_fleet_ids`: decrement `fleet.survey_ticks_remaining`. When `<= 0`, remove from `surveying_fleet_ids`, upgrade `fleet.system_id` to `"surveyed"` (and ensure its neighbors are at least `"known"`), and emit `SimEvent.TYPE_SYSTEM_SURVEYED`.
- `NewGameSetup.create_default_game()`:
  - Calls `ExplorationSystem.initialize_starting_knowledge(state, home_system_id)` (sets home system `"surveyed"`, direct lane neighbors `"known"`).
  - Spawns one free `TEST-scout` ship (full fuel) in a fleet named `"1st Scout Flotilla"` at `home_system_id` (alongside the existing starter fleet/setup, or replacing the placeholder starter scout if appropriate while keeping Slice 4/5 tests passing—verify all existing tests!).

### 5.3 UI & Docs
- `ui/main.gd` + `galaxy_view.gd` + `system_view.gd` + `planet_view.gd`:
  - Replace the Slice 4 temporary reveal logic with `state.get_system_knowledge(system_id)` when `not debug_reveal_all`:
    - `GalaxyView`: show only systems where knowledge != `"unknown"`, annotated with `[Known]` / `[Explored]` / `[Surveyed]`.
    - `SystemView`: show planet list for `"explored"` or `"surveyed"` systems; for `"known"` systems, show `"Unexplored — send a fleet to explore"`.
    - `PlanetView`: `deposits_visible = debug_reveal_all or (state.get_system_knowledge(planet.system_id) == "surveyed")`.
  - Keep `Debug: Reveal Galaxy` defaulted to `true` per project-owner testing instruction (clearly documented for pre-launch disable).
- `ui/views/fleet_panel.gd`: add `Survey System` button (enabled for idle scout fleets in un-surveyed systems) and show survey progress (`Surveying: 2/4t`).
- `ui/views/event_log_panel.gd`: format `SystemDiscovered`, `SystemExplored`, `SurveyStarted`, and `SystemSurveyed`.
- Save this spec as `docs/slices/08-exploration-and-fog-of-war.md`, mark Slice 8 `(done)` in `docs/ROADMAP.md`, and record Slice 8 MVP defaults in `docs/decisions.md`.

## 6. Deliverables

- `sim/systems/exploration_system.gd` (+ `.uid`), `sim/core/world_state.gd`, `sim/data/fleet.gd`, `sim/core/command.gd`, `sim/core/sim_event.gd`, `sim/core/simulation_engine.gd`, `sim/generation/new_game_setup.gd`, `sim/systems/movement_system.gd`, `sim/systems/README.md`
- `ui/main.gd`, `ui/views/galaxy_view.gd`, `ui/views/system_view.gd`, `ui/views/planet_view.gd`, `ui/views/fleet_panel.gd`, `ui/views/event_log_panel.gd`
- `tests/test_exploration_and_fog.gd` (written first, failing before implementation)
- `docs/slices/08-exploration-and-fog-of-war.md`, `docs/ROADMAP.md`, `docs/decisions.md`

## 7. Verification

- Show `tests/test_exploration_and_fog.gd` fails before implementation.
- `tests/test_exploration_and_fog.gd` verifies:
  1. New game starts with home system `"surveyed"`, direct neighbors `"known"`, all other systems `"unknown"`, and one free `TEST-scout` fleet with full fuel.
  2. Sending the scout to a `"known"` neighbor upgrades that neighbor to `"explored"` and discovers its neighbors as `"known"`, while keeping deposits hidden until surveyed.
  3. Issuing `SurveySystem` with the scout ticks down `SURVEY_TICKS`, upgrades the system to `"surveyed"`, and reveals planet deposits; issuing `SurveySystem` with a non-scout fleet or on an already-surveyed system rejects (`OrderRejected`).
  4. With `debug_reveal_all = false`, GalaxyView hides `"unknown"` systems, SystemView hides planets in `"known"` systems, and PlanetView reveals deposits only after `"surveyed"`.
  5. Scale check: 2,000 systems, 1,000 ticks with active exploration stays well within budget.
- `./tests/check.sh` exits `0` with `All checks passed.` and zero `SCRIPT ERROR`s.

## 8. Out of scope

Autonomous multi-system exploration orders (post-Slice-8 stretch), autonomous fuel-aware logistics (Slice 9), colonization/outposts (Slice 10), and save/load (Slice 12).

## 9. Learning walkthrough

Explain briefly in plain English why empire knowledge lives in `WorldState.system_knowledge` instead of flags on `StarSystem`, and how the four states (`unknown -> known -> explored -> surveyed`) separate seeing a star on the map from knowing its planets and knowing its deposits.

Then give the project owner one small scratch-copy exercise: launch the game, toggle `Debug: Reveal Galaxy` OFF, fly `1st Scout Flotilla` to a `[Known]` neighbor, observe its planets appear as `[Explored]` with deposits still hidden, click `Survey System`, and watch the deposits appear in Planet View after 4 ticks.
