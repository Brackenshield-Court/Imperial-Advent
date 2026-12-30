# Slice 7b: Shipyards and Refuelling

## 1. Task and context

Slice 7 added the four fixed `TEST-*` ship classes with build costs, fuel tanks, and fuel burn rates. Slice 7b adds the `shipyard` orbital building, per-planet ship construction queues, per-ship fuel tanks, weakest-ship fuel checks on `MoveFleet`, per-hop fuel consumption, and automatic refuelling at owned planets holding `fuel`.

## 2. Before writing code

- Read `AGENTS.md`, `docs/ROADMAP.md`, and `docs/decisions.md`.
- Write acceptance tests (`tests/test_shipyards_and_refuelling.gd`) before writing the implementation, and confirm they fail before implementation.
- Preserve all Slice 1–7 tests unchanged.

## 3. Objective

Deliver shipyards, ship fuel, and refuelling so that:
1. `content/buildings.json` adds `shipyard` ("Orbital Shipyard", orbital slot, `energy_use: 4`).
2. Owned planets with a `shipyard` can queue ships via `Command.TYPE_QUEUE_SHIP`, paying `build_cost` from local stockpile, ticking down while powered, and spawning a named `Ship` with full fuel into a fleet in the planet's system.
3. Every `Ship` carries `fuel: int`. `MoveFleet` checks the route's total fuel cost (`hops * design.fuel_burn_per_jump`) against every ship in the fleet (the weakest ship governs) and rejects routes the fleet cannot finish (`OrderRejected`).
4. Each hop departure deducts `design.fuel_burn_per_jump` from every ship in the fleet.
5. Idle fleets in a system with an owned planet holding `fuel` refuel automatically from that planet's stockpile.
6. PlanetView supports queueing ships when a shipyard is present; FleetPanel displays per-ship fuel and weakest-ship remaining jump range.
7. `./tests/check.sh` exits `0` with `All checks passed.` and zero `SCRIPT ERROR`s.

## 4. Rules that apply

- **Strict `sim/` vs. `ui/` boundary:** All new sim classes extend `RefCounted` or `Resource` and implement `to_dict() -> Dictionary`.
- **Commands only:** Queueing ship construction goes through `Command.TYPE_QUEUE_SHIP`.
- **Scale with activity:** Planets with non-empty `ship_queue` belong to `_active_planet_ids`; refuelling iterates only over idle player fleets (never scanning all 2,000 systems per tick).
- **Backwards compatibility:** Ships whose `ShipDesign.fuel_burn_per_jump == 0` burn 0 fuel so Slice 1–6b tests remain unaffected.
- **Public repository hygiene:** No personal names, internal metadata, or secrets in code, docs, commits, or PR descriptions.

## 5. Scope and data

### 5.1 Shipyard building (`content/buildings.json`)
Add (MVP default, flagged for post-Slice-8 review):
- `shipyard` ("Orbital Shipyard"): `slot_type: "orbital"`, `allowed_planet_types: ["rocky", "icy", "gas_giant", "asteroid_belt"]`, `extracts_resource: ""`, `base_output_per_tick: 0`, `energy_output: 0`, `energy_use: 4`, `upkeep: {}`, `build_cost: {"titanium": 50, "tungsten": 20, "hull_parts": 2}`, `build_ticks: 20`, `default_recipe_id: ""`, `unlocked_by: ""`.

### 5.2 Data model (`sim/data/`, `sim/core/world_state.gd`)
- `sim/data/ship.gd`: add `fuel: int = 0` (included in `to_dict()`).
- New `sim/data/ship_construction_item.gd` (+ `.uid`, `class_name ShipConstructionItem extends RefCounted`): `id: int`, `ship_class_id: String`, `ticks_remaining: int`, `total_ticks: int`, `to_dict() -> Dictionary`.
- `sim/data/planet.gd`: add `ship_queue: Array[ShipConstructionItem] = []` (included in `to_dict()`).
- `sim/core/world_state.gd`: add `next_ship_id: int = 1`, `next_fleet_id: int = 1`, `next_ship_construction_id: int = 1` (included in `to_dict()`). Ensure `SimulationEngine.set_state()` or ship spawning never collides with existing ship/fleet IDs (`max(next_id, existing_max + 1)`).

### 5.3 Commands, Events, Fuel & Refuelling
- Commands (`sim/core/command.gd`, `SimulationEngine`):
  - `Command.TYPE_QUEUE_SHIP` (`engine.enqueue_queue_ship(target_tick, planet_id, ship_class_id)`): validates owned planet, planet has at least one `shipyard` building, valid `ship_class_id` in `ship_classes`, and local stockpile covers `build_cost`. Deducts `build_cost`, appends `ShipConstructionItem`, marks `planet_id` active, emits `SimEvent.TYPE_SHIP_QUEUED`. Otherwise emits `SimEvent.TYPE_ORDER_REJECTED`.
- Events (`sim/core/sim_event.gd`):
  - `TYPE_SHIP_QUEUED`, `TYPE_SHIP_COMPLETED`, `TYPE_SHIP_REFUELED`.
- Shipyard ticking (`EconomySystem.step()`):
  - After energy balance, if `planet.ship_queue` is non-empty AND the planet has an active (powered, un-stalled) `shipyard`, decrement `ship_queue[0].ticks_remaining` by 1. On brownout, ship construction pauses without losing progress.
  - When `ticks_remaining <= 0`: pop item, ensure a matching `ShipDesign` exists in `state.ship_designs`, spawn `Ship` with name `"%s #%d" % [ship_class_id, ship_id]` and `fuel = design.fuel_capacity`, create a new `Fleet` at `planet.system_id` named `"Fleet #%d" % fleet_id` (setting `auto_haul = true` if `design.role == "hauler"`, and registering in `_auto_hauler_fleet_ids` if applicable), emit `SimEvent.TYPE_SHIP_COMPLETED`.
- Fuel check & burn (`MovementSystem`):
  - On `MoveFleet`: compute route (`hops = route.size()`). For every ship in the fleet whose design has `fuel_burn_per_jump > 0`, compute `required = hops * design.fuel_burn_per_jump` (note: if the fleet is already `in_transit`, its current hop's fuel was already deducted at departure, so only the new rerouted hops after the current jump are checked). If any ship has `ship.fuel < required`, reject with `SimEvent.TYPE_ORDER_REJECTED` citing insufficient fuel and the limiting ship.
  - On hop departure (`_start_next_hop`): deduct `design.fuel_burn_per_jump` from each ship in the fleet (`max(0, ship.fuel - burn)`).
  - Add helper `MovementSystem.fleet_max_jumps(state: WorldState, fleet: Fleet) -> int` returning the minimum remaining jumps across all fuel-using ships in the fleet (or `-1` if no ship uses fuel).
- Refuelling (`EconomySystem.step_refuelling(state: WorldState)` or `RefuelSystem.step()`, MVP default `REFUEL_PER_TICK = 20` per ship per tick — flagged for post-Slice-8 fuel tuning):
  - For each idle fleet (sorted by `fleet.id`), find owned planets in `fleet.system_id` (sorted by `planet.id`) with `planet.get_stockpile("fuel") > 0`.
  - For each ship in `fleet.ship_ids` needing fuel (`ship.fuel < design.fuel_capacity`), transfer `min(need, REFUEL_PER_TICK, available_fuel)` from planet stockpile to `ship.fuel` and emit `SimEvent.TYPE_SHIP_REFUELED`.

### 5.4 UI & Docs
- `ui/views/planet_view.gd`: when an owned planet has a `shipyard`, show `Shipyard Queue`, `Queue Ship` selector (listing all 4 `TEST-*` classes with cost & range), and `Build Ship` button (`engine.enqueue_queue_ship(...)`).
- `ui/views/fleet_panel.gd`: display each ship's current/max fuel and the fleet's weakest-ship jump range (`X jumps`).
- `ui/views/event_log_panel.gd`: format `ShipQueued`, `ShipCompleted`, and `ShipRefueled`.
- Save this spec as `docs/slices/07b-shipyards-and-refuelling.md`, mark Slice 7b `(done)` in `docs/ROADMAP.md`, and record Slice 7b MVP defaults in `docs/decisions.md`.

## 6. Deliverables

- `content/buildings.json`
- `sim/data/ship.gd`, `sim/data/ship_construction_item.gd` (+ `.uid`), `sim/data/planet.gd`, `sim/core/world_state.gd`, `sim/core/command.gd`, `sim/core/sim_event.gd`, `sim/core/simulation_engine.gd`, `sim/systems/economy_system.gd`, `sim/systems/movement_system.gd`, `sim/systems/README.md`
- `ui/views/planet_view.gd`, `ui/views/fleet_panel.gd`, `ui/views/event_log_panel.gd`, `ui/main.gd`
- `tests/test_shipyards_and_refuelling.gd` (written first, failing before implementation)
- `docs/slices/07b-shipyards-and-refuelling.md`, `docs/ROADMAP.md`, `docs/decisions.md`

## 7. Verification

- Show `tests/test_shipyards_and_refuelling.gd` fails before implementation.
- `tests/test_shipyards_and_refuelling.gd` verifies:
  1. `QueueShip` requires a `shipyard` and sufficient local stockpile (rejecting otherwise), deducts `build_cost`, pauses on brownout, and spawns each of the 4 `TEST-*` ship types with full fuel and deterministic names.
  2. `MoveFleet` checks the weakest ship's fuel against route hops, rejects out-of-range orders (`OrderRejected`), and deducts `fuel_burn_per_jump` on each hop departure.
  3. Flying a `TEST-scout` until fuel runs low, returning to an owned planet with `fuel` in stockpile, refuels the scout back to full capacity and deducts the exact fuel from the planet stockpile (`ShipRefueled`).
  4. Determinism holds across identical seeds and command streams.
- `./tests/check.sh` exits `0` with `All checks passed.` and zero `SCRIPT ERROR`s.

## 8. Out of scope

Exploration and fog of war (Slice 8), fuel-aware automatic hauling across multi-hop networks (Slice 9), fleet splitting/merging (open question), and colonization (Slice 10).

## 9. Learning walkthrough

Explain briefly in plain English why `MoveFleet` validates route fuel against the fleet's weakest ship upfront rather than stranding a fleet mid-route, and why refuelling draws from an owned planet's `fuel` stockpile instead of refilling for free.

Then give the project owner one small scratch-copy exercise: in a scratch copy of `tests/test_shipyards_and_refuelling.gd`, pair a full-tank `TEST-scout` (range 8) and a full-tank `TEST-colony` (range 3) in one fleet, predict whether a 4-hop `MoveFleet` succeeds or rejects, and verify.
