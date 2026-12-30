# Slice 6b: Automatic Hauling Prototype

## 1. Task and context

Slice 6 delivered multi-input/multi-output production chains and planetary construction queues. Per `docs/ROADMAP.md` and `docs/decisions.md` (Slice 2b decision 6), Slice 6b builds an early automatic hauling prototype between two pre-owned planets with pre-placed `TEST-hauler` ships so logistics matching, command-driven transfers, and hauler decision visibility are proven before Slices 7–8.

Per project-owner approval (Dec 30, 2026), Slice 6b is verified via comprehensive automated headless tests logging every hauler's job/skip decision and end-to-end goods delivery, with manual playtest deferred to the post-Slice-8 review list.

## 2. Before writing code

- Read `AGENTS.md`, `docs/ROADMAP.md`, and `docs/decisions.md`.
- Write acceptance tests (`tests/test_hauling_prototype.gd`) before writing the implementation, and confirm they fail before implementation.
- Preserve all Slice 1–6 tests unchanged.

## 3. Objective

Deliver an automatic hauling prototype so that:
1. `ShipDesign` carries `cargo_capacity`, `Planet` carries `stock_targets` and `stock_priorities`, and `Fleet` carries `auto_haul`, `cargo`, `haul_job`, and `last_haul_decision` (all serialized deterministically via `to_dict()`).
2. `HaulingSystem` matches unmet planet requests (`stockpile < target`, ordered by priority then deficit) against surplus offers (`stockpile > target`) on owned planets and directs `auto_haul` fleets strictly via `Command`s (`HaulAssign`, `HaulLoad`, `HaulUnload`, `MoveFleet`).
3. Every hauler records a clear, human-readable `last_haul_decision` explaining why it took or skipped a job, and emits `HaulAssigned`, `HaulLoaded`, `HaulDelivered`, and transition-only `HaulSkipped` events.
4. `NewGameSetup.create_hauling_prototype(seed)` builds the two-planet prototype (Extractor World with surplus `titanium_ore`, Refinery World with `ore_refinery` and stock target `60`, plus 2 `TEST-hauler` fleets) so automated haulers supply the refinery and produce refined `titanium` without manual orders.
5. `FleetPanel` displays fleet cargo, active haul job, and `last_haul_decision`; `EventLogPanel` formats hauling events.
6. `./tests/check.sh` exits `0` with `All checks passed.` and zero `SCRIPT ERROR`s.

## 4. Rules that apply

- **Commands only:** Automatic hauler assignment, loading, unloading, and movement MUST go through the `SimulationEngine` command queue—never mutating `Fleet.cargo` or `Planet.stockpile` directly outside command application.
- **Strict `sim/` vs. `ui/` boundary:** All new sim classes extend `RefCounted` or `Resource` and implement `to_dict() -> Dictionary`.
- **Scale with activity:** `HaulingSystem` iterates only over auto-hauler fleets and owned planets (`owner_id == 1` tracked or filtered without scanning unowned galaxy planets per tick; track `_owned_planet_ids` and `_auto_hauler_fleet_ids` on `SimulationEngine`).
- **Determinism:** Sort requests by `(priority desc, deficit desc, planet_id asc, resource_id asc)`, offers by `(surplus desc, planet_id asc)`, and hauler fleets by `fleet_id asc`.
- **Public repository hygiene:** No personal names, internal metadata, or secrets in code, docs, commits, or PR descriptions.

## 5. Scope and data

### 5.1 Data model updates (`sim/data/`)
- `sim/data/ship_design.gd`: add `cargo_capacity: int = 0` (trailing optional constructor arg, serialized in `to_dict()`).
- `sim/data/planet.gd`: add `stock_targets: Dictionary = {}` (`res_id -> int`) and `stock_priorities: Dictionary = {}` (`res_id -> int`, default `1`), serialized with sorted keys in `to_dict()`.
- `sim/data/fleet.gd`: add:
  - `auto_haul: bool = false`
  - `cargo: Dictionary = {}` (`res_id -> int`, sorted keys in `to_dict()`)
  - `haul_job: Dictionary = {}` (`{}` when idle; otherwise `{"resource_id", "amount", "source_planet_id", "dest_planet_id", "phase"}` where `phase` is `"to_pickup"` or `"to_dropoff"`)
  - `last_haul_decision: String = ""`
  - Helper `get_cargo_capacity(state: WorldState) -> int` summing `ShipDesign.cargo_capacity` across `ship_ids`, and `get_cargo_used() -> int`.
  - All new fields serialized in `to_dict()`.

### 5.2 Commands & Events (`sim/core/`)
- New `Command` types:
  - `TYPE_SET_STOCK_TARGET` (`planet_id`, `resource_id`, `target`, `priority`)
  - `TYPE_HAUL_ASSIGN` (`fleet_id`, `source_planet_id`, `dest_planet_id`, `resource_id`, `amount`, `reason`)
  - `TYPE_HAUL_LOAD` (`fleet_id`, `planet_id`, `resource_id`, `amount`)
  - `TYPE_HAUL_UNLOAD` (`fleet_id`, `planet_id`, `resource_id`, `amount`)
- New `SimEvent` types:
  - `TYPE_STOCK_TARGET_SET`
  - `TYPE_HAUL_ASSIGNED`
  - `TYPE_HAUL_LOADED`
  - `TYPE_HAUL_DELIVERED`
  - `TYPE_HAUL_SKIPPED` (emitted only when `last_haul_decision` changes to a new skip reason, avoiding per-tick log spam).

### 5.3 `HaulingSystem` (`sim/systems/hauling_system.gd`)
**design spec MVP defaults (flagged for post-Slice-8 project-owner review):**
- Keep level equals `stock_target` (surplus offered = `max(0, stockpile - target)`; request deficit = `max(0, target - stockpile)`).
- `TEST-hauler` `cargo_capacity = 50`.
- Per-tick reservation awareness: subtract already-assigned inbound haul job amounts for `(dest_planet_id, resource_id)` from open deficit and outbound assigned amounts for `(source_planet_id, resource_id)` from available surplus so two haulers don't pile onto the same small job unnecessarily.
- Execution flow inside `SimulationEngine.step()`:
  - Apply any due hauling commands (`SetStockTarget`, `HaulAssign`, `HaulLoad`, `HaulUnload`) in Phase 1 alongside `MoveFleet` and economy commands.
  - After Phase 2 (Movement) and Phase 3 (Economy), run `HaulingSystem.step(state, route_finder, _owned_planet_ids, _auto_hauler_fleet_ids)` which inspects each auto-hauler fleet (sorted by `fleet_id`):
    - If `fleet.in_transit`: record `"Skipped: in transit"` (without spamming events) and continue.
    - If `fleet.haul_job` is active:
      - Phase `"to_pickup"`: if at `source_planet.system_id`, enqueue `HaulLoad` for `state.tick + 1` (or current/next tick cleanly); else if idle elsewhere, enqueue `MoveFleet` to `source_planet.system_id`.
      - Phase `"to_dropoff"`: if at `dest_planet.system_id`, enqueue `HaulUnload`; else if idle elsewhere, enqueue `MoveFleet` to `dest_planet.system_id`.
    - If `fleet.haul_job` is empty (idle hauler):
      - Match highest-priority reachable `(source_planet, dest_planet, resource_id)` with `amount = mini(fleet_capacity, mini(avail_surplus, open_deficit))` > 0.
      - If found: enqueue `HaulAssign` with plain-English `reason` (e.g., `"Took job: 50 titanium_ore from <Src> -> <Dst> (priority 2, deficit 60)"`).
      - If not found: record exact skip reason (`"Skipped: zero cargo capacity"`, `"Skipped: no unmet stock targets"`, `"Skipped: no surplus offers"`, or `"Skipped: no reachable route"`) and emit `HaulSkipped` if reason changed.

### 5.4 Prototype fixture (`sim/generation/new_game_setup.gd`) & UI (`ui/`)
- Add `NewGameSetup.create_hauling_prototype(p_seed: int = 1, system_count: int = 30) -> WorldState`:
  - Starts from `create_sandbox(p_seed, system_count)`.
  - Claims a second planet in a lane-connected neighbor of `home_system_id` (preferring rocky/icy) as `owner_id = 1` (**Refinery World**), placing `solar_array` + `ore_refinery` (`refine_titanium`), setting `stock_targets = {"titanium_ore": 60}`, `stock_priorities = {"titanium_ore": 2}`, and `0` `titanium_ore`.
  - Sets `home_planet` (**Extractor World**) `stockpile["titanium_ore"] = 120`, `stock_targets = {"titanium_ore": 20}`, `stock_priorities = {"titanium_ore": 1}`.
  - Registers `ShipDesign` `TEST-hauler` (`cargo_capacity = 50`) and spawns 2 `TEST-hauler` fleets (`auto_haul = true`) at `home_system_id`.
- Update `ui/views/fleet_panel.gd`: display `Auto-Haul: ON/OFF`, `Cargo: ...`, `Haul Job: ...`, and `Last Decision: <fleet.last_haul_decision>`.
- Update `ui/views/event_log_panel.gd`: format `StockTargetSet`, `HaulAssigned`, `HaulLoaded`, `HaulDelivered`, `HaulSkipped`.
- Save this spec as `docs/slices/06b-automatic-hauling-prototype.md`, mark Slice 6b `(done — headless verified; manual playtest queued post-Slice-8)` in `docs/ROADMAP.md`, and record Slice 6b design spec MVP defaults in `docs/decisions.md`.

## 6. Deliverables

- `sim/data/ship_design.gd`, `sim/data/planet.gd`, `sim/data/fleet.gd`
- `sim/core/command.gd`, `sim/core/sim_event.gd`, `sim/core/simulation_engine.gd`
- `sim/systems/hauling_system.gd` (+ `.uid`), `sim/systems/README.md`
- `sim/generation/new_game_setup.gd`
- `ui/views/fleet_panel.gd`, `ui/views/event_log_panel.gd`
- `tests/test_hauling_prototype.gd` (written first, failing before implementation)
- `docs/slices/06b-automatic-hauling-prototype.md`, `docs/ROADMAP.md`, `docs/decisions.md`

## 7. Verification

- Show `tests/test_hauling_prototype.gd` fails before implementation.
- `tests/test_hauling_prototype.gd` verifies:
  1. Two-planet prototype runs end-to-end with zero manual orders: haulers pick up `titanium_ore` from Extractor World, cross the hyperlane, deliver it to Refinery World, and Refinery World refines `titanium` from the delivered ore.
  2. Every hauler's `last_haul_decision` explains why it took a job and why it skipped once Refinery World's target is satisfied (and `HaulSkipped` does not spam every tick).
  3. Priority ordering: a higher-priority request is served before a lower-priority request deterministically.
  4. All hauler state changes (assign, load, move, unload) occur via `Command`s and emit `HaulAssigned`, `HaulLoaded`, `HaulDelivered`.
  5. Unreachable / no-surplus cases record clear skip reasons without crashing.
- `./tests/check.sh` exits `0` with `All checks passed.` and zero `SCRIPT ERROR`s.

## 8. Out of scope

Fuel burn and fuel-aware hauling (Slices 7b & 9), distance limits and stuck-hauler board (Slice 11), UI controls for toggling manual/auto haul or editing stock targets (Slice 9), and full multi-colony logistics tuning.

## 9. Learning walkthrough

Explain briefly in plain English why hauler job matching deducts already-in-flight job amounts from open deficits, why even automatic haulers must issue `Command`s rather than teleporting cargo, and how `last_haul_decision` makes autonomous AI debuggable.

Then give the project owner one small scratch-copy exercise: in a scratch copy of `tests/test_hauling_prototype.gd`, raise Refinery World's `titanium_ore` target from `60` to `120` with two haulers of capacity `50`, predict how many hauler trips are dispatched and what each hauler's `last_haul_decision` says, and verify.

### Walkthrough

When a hauler takes a job, the goods have not arrived yet. If every idle hauler looked only at the destination's current stockpile, several haulers could choose the same shortage and deliver more than needed. Subtracting goods already assigned to that destination leaves only the demand that still needs a hauler. The same calculation protects the source planet's reserve.

Automatic haulers issue commands because every change to game state must use the same validated path. The engine checks location, ownership, capacity, and available goods when the command is applied, and records events describing the transfer. This makes automatic and player orders follow identical rules and preserves deterministic results.

`last_haul_decision` shows the reason for a hauler's latest action or wait. A player or developer can distinguish a satisfied destination from a lack of surplus or a missing route without reconstructing the whole simulation. `HaulSkipped` events record changes in that reason without adding an event on every tick.

### Scratch-copy exercise

Copy the test to create a scratch copy, but remove the copy before running the full test suite. In the scratch copy, change Refinery World's `titanium_ore` target to 120 through a test setup adjustment before creating the engine.

For a stable comparison, also remove buildings from both owned planets before starting the engine. Prediction: each of the two capacity-50 haulers takes one initial trip, delivering 100 ore together. Extractor World then has only its 20-ore reserve, leaving Refinery World 20 short of 120. Both haulers finish with `Skipped: no surplus offers`. Verify by printing the `HaulAssigned` events and each hauler's final decision after 100 ticks.

With the normal buildings left active, the first two trips are still 50 each. After that, the home mine and the refinery keep changing stock, so further trips are dispatched; the number depends on how many ticks the test runs.
