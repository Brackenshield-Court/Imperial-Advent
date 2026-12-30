# Slice 4: Text UI Shell

## 1. Task and context

Imperial Advent now has a headless, deterministic simulation core (`sim/`), seeded 30-system galaxy generation (Slice 2), and cached Dijkstra pathfinding with multi-hop movement, pass-through events, and mid-jump rerouting (Slice 3, merged at `363aeed`).

Slice 4 builds the first playable window: a text-first Godot `Control` UI shell under `ui/` that lets the player inspect the galaxy, systems, and planets, control simulation time, read and filter the event log, and order a fleet across the galaxy—while keeping `sim/` completely decoupled from `ui/`.

## 2. Before writing code

- Read `AGENTS.md`, `docs/ROADMAP.md`, and `docs/decisions.md`. Flag any conflict with this spec to the project owner before coding.
- Verify Godot `4.4.1.stable.official.49a5bc7b6` is available (and wait for explicit per-item binary approval if it must be installed).
- Post a plan-only first step listing all files to add/edit, scene/node structure, and test plan, and wait for the project owner's OK.
- Write the acceptance test (`tests/test_ui_smoke.gd`) before writing the UI implementation, and confirm it fails before implementation.

## 3. Objective

Deliver a clean, modular, text-only Godot `Control` shell (`res://ui/main.tscn`) that:
1. Initializes a playable 30-system sandbox with one starter fleet in `home_system_id`.
2. Provides **Galaxy**, **System**, and **Planet** text views with clear navigation between them.
3. Provides **Time controls** (Pause, 1x / 2x / 5x / 10x speed, and `+1 Tick` single-step) using a frame-rate-independent tick accumulator.
4. Provides a **Fleet & Orders** panel that shows fleet status/ships, previews routes (read-only via `SimulationEngine.find_route`), and issues `MoveFleet` commands (including mid-jump rerouting) exclusively through `SimulationEngine`.
5. Provides a scrollable **Event Log** panel with a toggle to show/hide `FleetPassedThrough` events.
6. Provides a **`Debug: Reveal Galaxy`** toggle that reveals all systems and planet deposits until Slice 8 adds real exploration and fog of war—without adding premature `explored`/`known` flags to `WorldState`.
7. Passes a headless UI smoke test (`tests/test_ui_smoke.gd`) and full `./tests/check.sh`.

## 4. Rules that apply

- **Strict `sim/` vs. `ui/` boundary:** `sim/` scripts extend only `RefCounted` or `Resource` and must never reference `ui/`, `Node`, `Control`, `_process`, `Time`, `OS`, `Engine`, or global RNG. `tests/check.sh` and `tests/test_architecture.gd` enforce this.
- **Commands only:** `ui/` may read `WorldState` and call read-only queries like `SimulationEngine.find_route(...)`, but every state change during play must go through `SimulationEngine.enqueue_move_fleet(...)` / `enqueue_command(...)`.
- **Knowledge discipline:** Do not add `explored` or `known` fields to `StarSystem`, `Planet`, or `WorldState` in this slice (those belong to Slice 8). The `Debug: Reveal Galaxy` toggle is a pure read-only visibility projection in the UI layer.
- **Static typing & warnings:** Respect `project.godot` strict typing (`untyped_declaration=2`, `unsafe_property_access=1`, `unsafe_method_access=1`) across both `sim/` and `ui/`.
- **Performance:** Only refresh UI lists/labels when `state.tick` advances or a user action (selection, order, filter, toggle) occurs—never rebuild UI trees on idle `_process` frames. Cap ticks stepped per frame (e.g., max 5) to avoid frame stalls.
- **Public repository hygiene:** No personal names, internal metadata, or secrets in code, docs, commits, or PR descriptions.

## 5. Scope and data

### 5.1 Starter sandbox helper (`sim/generation/new_game_setup.gd`)
`GalaxyGenerator.generate(state, 30)` creates systems, lanes, and planets, but no ships or fleets. Add a small, deterministic helper `NewGameSetup` (`class_name NewGameSetup`, `extends RefCounted`) in `sim/generation/new_game_setup.gd`:
- `static func create_sandbox(seed: int = 1, system_count: int = 30) -> WorldState`
- Calls `GalaxyGenerator.generate(state, system_count)`.
- Registers 1 starter `ShipDesign` (`id: 1`, `name: "TEST-scout"`), matching the roadmap's `TEST-<role>` convention.
- Registers 1 starter `Ship` (`id: 1`, `name: "ISS Pioneer"`, `design_id: 1`).
- Registers 1 starter `Fleet` (`id: 1`, `name: "1st Scout Flotilla"`, `system_id: state.home_system_id`, `ship_ids: [1]`).
- Leaves `tick = 0`, `command_queue` empty, `event_log` empty.

### 5.2 Main scene & layout (`ui/main.tscn`, `ui/main.gd`)
Set `application/run/main_scene="res://ui/main.tscn"` in `project.godot`. Root node `Main` (`Control`, full-rect anchor) holds `WorldState`, `SimulationEngine`, UI navigation state (`selected_system_id`, `selected_planet_id`, `selected_fleet_id`, `active_view`), time state (`paused: bool = true`, `speed_multiplier: int = 1`, `_tick_accumulator: float = 0.0`), and `debug_reveal_all: bool = true` (decided by the project owner for testing; must be flipped to `false` / replaced by Slice 8 exploration before launch).

- **Top bar:**
  - Clock label: `Tick <tick> (Day <day>, <hour>:00)` where `day = (tick / 24) + 1`, `hour = tick % 24`.
  - Time buttons: `Pause`, `1x` (1 tick/s), `2x` (2 ticks/s), `5x` (5 ticks/s), `10x` (10 ticks/s), and `+1 Tick` (steps exactly 1 tick immediately, useful while paused). Keyboard shortcut: `Space` toggles pause.
  - Seed display (`Seed: <N>`) and `Debug: Reveal Galaxy` `CheckButton` (default `true` for testing; documented to disable/replace for launch).
  - View switcher buttons: `Galaxy`, `System`, `Planet` (with current breadcrumb text).
- **Visibility projection (read-only until Slice 8):**
  - When `debug_reveal_all == true`: all systems and all planet deposits are visible.
  - When `debug_reveal_all == false`: visible systems are `home_system_id`, its direct 1-hop lane neighbors, and any system currently holding a player fleet (plus its 1-hop neighbors). Planet deposits are shown for `home_system_id` and hidden (`"Unrevealed — enable Debug Reveal"`) elsewhere.
  - Keep this projection in one small helper method so Slice 8 can replace it cleanly with `sim/` empire knowledge.
- **Primary view area (`ui/views/`):**
  - **Galaxy view (`ui/views/galaxy_view.gd`):** Scrollable sorted list of visible systems (`[id] Name`, `[HOME]` badge, planet count, lane count, fleet count). Selecting a system shows a compact summary (connected lanes with `travel_ticks`, fleets present) and an `Open System` action (or double-click).
  - **System view (`ui/views/system_view.gd`):** Header (`Name`, `ID`, coordinates), clickable list of connected hyperlanes (`-> Neighbor Name (N ticks)` to jump to that system if visible), list of planets (`Orbit N: Name — type, size N`, deposit count/summary), and list of fleets currently at or arriving in this system. Clicking a planet opens Planet view.
  - **Planet view (`ui/views/planet_view.gd`):** Header (`Name`, parent system button to jump back, `Orbit`, `Type`, `Size`), deposits list (`resource_id: richness N` sorted by key, or hidden notice when unrevealed), and a minimal read-only placeholder line (`Stockpiles & Buildings: coming in Slices 5–6`) with no fake sim fields.
- **Right panel — Fleet & Orders (`ui/views/fleet_panel.gd`):**
  - Lists all fleets with ships (`name`, `design`, `hull`) and live movement status:
    - Idle: `Stationed at <System Name>`
    - In transit: `In transit -> <Next System> (arrives tick <arrival_tick>) | Final: <Final System> (<hops> hops left)`
  - Destination selector populated with visible systems (excluding current system when idle, or showing valid reroute targets when in transit).
  - Live read-only route preview using `engine.find_route(...)` (for an in-transit fleet, preview from its current `destination_system_id`, matching Slice 3's finish-current-jump rerouting rule) displaying hop names and total `travel_ticks`, or `Unreachable`.
  - `Issue Move Order` button calls `engine.enqueue_move_fleet(state.tick, fleet.id, dest_id)`. If paused, show a subtle hint (`Order queued for tick N — unpause or press +1 Tick`).
- **Bottom panel — Event Log (`ui/views/event_log_panel.gd`):**
  - Displays `state.event_log` entries in readable text (`[Tick N] <EventType>: <details>`), newest-first or auto-scrolled to latest.
  - Checkbox `Show pass-through events` (default `true`) that filters `SimEvent.TYPE_FLEET_PASSED_THROUGH` in the UI without altering `state.event_log`.

### 5.3 Roadmaps and decisions updates
- In `docs/ROADMAP.md`: mark Slice 3 as `(done)` in its heading, and mark Slice 4 as `(done)` once verified.
- In `docs/decisions.md`: record Slice 4 decisions (starter sandbox setup in `sim/generation/new_game_setup.gd`, read-only visibility projection for `Debug: Reveal Galaxy` defaulting to `true` for testing (explicitly flagged to turn off/replace before launch in Slice 8), UI refresh-on-change discipline, and tick-rate / per-frame cap).

## 6. Deliverables

- `sim/generation/new_game_setup.gd` (and `.uid`)
- `ui/main.tscn`, `ui/main.gd`, and modular view scripts under `ui/views/`
- `project.godot` updated with `run/main_scene="res://ui/main.tscn"`
- `tests/test_ui_smoke.gd` (headless UI smoke test, auto-run by `tests/run_tests.sh`)
- `docs/slices/04-text-ui-shell.md` (this spec)
- Updates to `docs/ROADMAP.md` and `docs/decisions.md`

## 7. Verification

- Show that `tests/test_ui_smoke.gd` fails before UI implementation.
- `./tests/check.sh` exits `0` with `All checks passed.` and zero `SCRIPT ERROR`s (verifying both `sim/` architecture boundaries and headless UI smoke test).
- `tests/test_ui_smoke.gd` explicitly verifies:
  1. Main scene loads cleanly in headless mode, starts paused at tick 0 with 30 systems and 1 starter fleet in `home_system_id`.
  2. Starting with `Debug: Reveal Galaxy` on (`true`) shows all 30 systems; toggling it off restricts visibility to the local neighborhood (< 30) and hides non-home deposits, and toggling it back on restores all 30.
  3. Switching Galaxy -> System -> Planet views works without error.
  4. Issuing a multi-hop `MoveFleet` order through the UI enqueues a `Command`, advancing ticks produces `FleetDeparted`, `FleetPassedThrough` (when multi-hop), and `FleetArrived` in the Event Log, and toggling the pass-through filter hides/shows `FleetPassedThrough` entries without mutating `state.event_log`.
  5. Issuing a mid-jump reroute through the UI produces `FleetRedirected` and arrives at the new destination.
- Report the final diff summary and confirm no temporary edits remain.

## 8. Out of scope

Visual star maps, custom sprites/art, stockpiles, extraction, production chains, fuel burn, real exploration/fog-of-war state in `sim/` (Slice 8), fleet splitting/merging, save/load UI (Slice 12), and audio.

## 9. Learning walkthrough

Explain briefly in plain English how `ui/main.gd` drives fixed simulation ticks from `_process(delta)` without letting frame rate change simulation results, why the UI reads `WorldState` directly while still mutating state only via `Command`s, and how the temporary `Debug: Reveal Galaxy` projection avoids polluting `WorldState` before Slice 8.

Then give the project owner one small scratch-copy exercise: add a `20x` speed button (or change the default `1x` tick rate) in a scratch copy of `ui/main.gd`, predict whether the simulation's RNG state at tick 50 changes compared to `1x`, and verify.
