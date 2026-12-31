# Slice 9: Autonomous Logistics (v1) + Two-Tier Fuel Reserves

## 1. Task and context

Slices 1–8 and the post-Slice-8 playtest fixes built the galaxy, movement, economy, fixed ship classes, shipyards, refuelling, exploration, and the Slice 6b automatic hauling prototype. Slice 9 extends that prototype into the first full version of autonomous logistics.

## 2. Before writing code

- Read `AGENTS.md`, `docs/ROADMAP.md`, and `docs/decisions.md`.
- Write acceptance tests (`tests/test_autonomous_logistics.gd`) before implementation and confirm they fail before implementation.
- Preserve earlier tests, except the Slice 6b assertion that disabling auto-haul while carrying cargo is rejected. Slice 9 intentionally replaces that rule.

## 3. Objective

Upgrade the Slice 6b hauling prototype into the full Slice 9 autonomous logistics system:
1. Separate **target level** (request threshold) from **keep level** (offer threshold) per planet and resource, including `fuel`.
2. Add **two-tier fuel reserves** per planet: a `refuel_reserve` floor that protects ship refuelling fuel from commercial hauling, layered with the commercial `keep` level.
3. Make autonomous haulers **fuel-aware** (range checks, waiting to refuel before departure, returning to a reachable fuel planet when idle and low on fuel).
4. Support clean **auto/manual control switching** at any time, plus **manual load/unload** commands for fleets in manual mode.

**Done when:** A starved planet receives supplies (including fuel) from a surplus planet via player-built haulers with no manual hauler orders, commercial haulers respect `max(keep, refuel_reserve)` while ships can still refuel from `refuel_reserve`, haulers respect fuel range without spamming rejected move orders, and fleets can switch cleanly between auto and manual hauling.

## 4. Rules that apply

- **Commands only:** Every state change goes through validated commands processed by `SimulationEngine`.
- **Fuel reserves:** Commercial hauling respects both `keep` and `refuel_reserve`. Ship refuelling may use any local fuel.
- **Knowledge lives in `sim/`:** The UI only reads state and sends commands.
- **Scale with activity:** Hauling visits only tracked owned planets and automatic haulers, and finds refuelling fuel through the current system's planet list.
- **Determinism:** Identical inputs produce identical state and serialized output.
- **Compatibility:** `NewGameSetup.create_sandbox()` remains unchanged.
- **Public repository hygiene:** No personal names, internal metadata, or secrets in code, docs, commits, or PR descriptions.

## 5. Scope and data

### Data Model Changes

#### `Planet` (`sim/data/planet.gd`)
- Add `var stock_keep: Dictionary = {}` (`resource_id -> int`).
  - Serialized in `Planet.to_dict()` in sorted key order under `"stock_keep"`.
  - Default behavior when a resource has a `stock_targets[res]` entry but no `stock_keep[res]` entry: treat `keep` as `stock_targets[res]` (backward-compatible with Slice 6b tests).
- Add `var refuel_reserve: int = 0` (`int >= 0`).
  - Serialized in `Planet.to_dict()` under `"refuel_reserve"`.
- Helper methods on `Planet` (recommended):
  - `get_stock_keep(resource_id: String) -> int`: returns `int(stock_keep[resource_id])` if present, else `int(stock_targets.get(resource_id, 0))`.
  - `get_commerce_floor(resource_id: String) -> int`: returns `maxi(get_stock_keep(resource_id), refuel_reserve)` when `resource_id == "fuel"`, else `get_stock_keep(resource_id)`.

#### `Command` (`sim/core/command.gd`)
- Update `Command.set_stock_target`:
  ```gdscript
  static func set_stock_target(
      p_target_tick: int,
      p_sequence_number: int,
      p_planet_id: int,
      p_resource_id: String,
      p_target: int,
      p_priority: int = 1,
      p_keep: int = -1
  ) -> Command
  ```
  - Payload includes `"keep": p_keep` when `p_keep >= 0` (or always `"keep": p_keep` where `-1` means "default to `target`").
  - Validation in `HaulingSystem._apply_stock_target`:
    - `target >= 0`, `priority >= 0`.
    - Resolved `keep = target if p_keep < 0 else p_keep`.
    - Reject (`OrderRejected`) if `keep < target` (`"Keep level cannot be lower than stock target"`).
    - Store `planet.stock_targets[resource_id] = target`, `planet.stock_keep[resource_id] = keep`, `planet.stock_priorities[resource_id] = priority`.
    - Emit `StockTargetSet` with `"planet_id"`, `"resource_id"`, `"target"`, `"keep"`, `"priority"`.
- Add `Command.TYPE_SET_REFUEL_RESERVE = "SetRefuelReserve"` and factory `Command.set_refuel_reserve(p_target_tick, p_sequence_number, p_planet_id, p_amount)`:
  - Payload: `{"planet_id": p_planet_id, "amount": p_amount}`.
  - Validation: owned planet (`owner_id == 1`), integer `amount >= 0`.
  - Sets `planet.refuel_reserve = amount`.
  - Emits `SimEvent.TYPE_REFUEL_RESERVE_SET = "RefuelReserveSet"` with `{"planet_id": planet.id, "amount": amount}`.

### Requests, Offers & Two-Tier Fuel Reserves

#### Requests & Offers (`HaulingSystem`)
For each owned planet and each resource present in `stock_targets` (or `stock_keep`):
- `stock = planet.get_stockpile(resource_id)`
- `target = int(planet.stock_targets.get(resource_id, 0))`
- `commerce_floor = planet.get_commerce_floor(resource_id)` (which is `maxi(keep, refuel_reserve)` for `"fuel"`, and `keep` for all other resources)
- `deficit = target - stock - in_transit_in` -> posts **request** iff `deficit > 0`.
- `surplus = stock - commerce_floor - in_transit_out` -> posts **offer** iff `surplus > 0`.
- Because `keep >= target`, a planet can never simultaneously post a request and an offer for the same resource.
- Export-only planet: set `target = 0, keep = K` -> posts no requests, offers `stock - commerce_floor`.
- Import-only planet: set `target = T, keep = large` (or `keep = T` while consuming) -> requests up to `T`, never exports below `keep`.

#### Two-Tier Fuel Behavior
- **Commercial hauling (`HaulingSystem`):** Never assigns or loads `fuel` below `planet.get_commerce_floor("fuel")` (`maxi(keep, refuel_reserve)`).
  - Re-check at `_apply_assign` and `_apply_transfer` (`HaulLoad`) so reservations and changing `refuel_reserve`/`keep` are always honored.
- **Ship refuelling (`EconomySystem.step_refuelling`):** Unchanged floor of `0` — idle ships in the system may draw from the planet's entire `fuel` stockpile, including the `refuel_reserve` band. That is the purpose of `refuel_reserve`.

### Fuel-Aware Autonomous Haulers

#### Range Helpers (`MovementSystem`)
- Existing `MovementSystem.fleet_max_jumps(state, fleet) -> int` returns `-1` if no ship in the fleet burns fuel (unlimited range), else the minimum `ship.fuel / design.fuel_burn_per_jump` across fuel-burning ships.
- Add `MovementSystem.fleet_max_jumps_when_full(state, fleet) -> int` returning `-1` if no ship burns fuel, else the minimum `design.fuel_capacity / design.fuel_burn_per_jump`.
- Add helper `_system_has_refuel_fuel(state: WorldState, system_id: int) -> bool`: true iff any owned planet (`owner_id == 1`) in `system_id` has `get_stockpile("fuel") > 0`.

#### Job Matching Fuel Feasibility (`_match_job` & `_apply_assign`)
Given `fleet`, `source`, `dest`:
- `leg1_hops = 0` if `fleet.system_id == source.system_id` else `route(fleet -> source).size()` (reject if unreachable).
- `leg2_hops = 0` if `source.system_id == dest.system_id` else `route(source -> dest).size()` (reject if unreachable).
- `jumps_now = MovementSystem.fleet_max_jumps(state, fleet)`
- `jumps_full = MovementSystem.fleet_max_jumps_when_full(state, fleet)`
- If `jumps_full != -1`:
  - **Hard range check:** `leg1_hops <= jumps_full` and `leg2_hops <= jumps_full`. If not, this `(source, dest)` pair is out of fuel range.
  - **Can depart for pickup now?**
    - If `jumps_now < leg1_hops`:
      - If `_system_has_refuel_fuel(state, fleet.system_id)` -> fleet is currently refuelling in place; do NOT assign yet (`wait_for_refuel = true`).
      - Else -> cannot reach `source` on current fuel; pair is not currently flyable.
  - **Can complete leg 2 after pickup?**
    - If `_system_has_refuel_fuel(state, source.system_id)` -> fleet can refuel at `source` before `leg2`, so `leg2_hops <= jumps_full` suffices.
    - Else (no fuel at `source.system_id`) -> fleet must carry enough fuel for both legs: `jumps_now >= leg1_hops + leg2_hops` (or if refuelling at current system, `jumps_full >= leg1_hops + leg2_hops`).
- **Skip reasons:**
  - `SKIP_REFUELING = "Skipped: waiting to refuel"`
  - `SKIP_FUEL = "Skipped: insufficient fuel for route"`
  - If all candidate jobs failed only because the fleet is currently refuelling in place, skip with `SKIP_REFUELING`.

#### Active Job Fuel Handling (`_continue_job`)
- When `fleet.system_id != target_planet.system_id`:
  - Compute `route` and `hops = route.size()`.
  - If `route.is_empty()`: skip with `SKIP_ROUTE`.
  - Check `jumps_now` and `jumps_full`:
    - If `jumps_now == -1` or `jumps_now >= hops`: enqueue `MoveFleet(fleet.id, target_planet.system_id)`.
    - Else if `jumps_full >= hops` and `_system_has_refuel_fuel(state, fleet.system_id)`: skip with `SKIP_REFUELING` (do NOT enqueue a `MoveFleet` that would be rejected).
    - Else: skip with `SKIP_FUEL`.

#### Idle Low-Fuel Return to Refuel
- In `_match_job`, when no job can be taken because of fuel (i.e. `offered` was true, no job assigned, not already in a system with `_system_has_refuel_fuel(state, fleet.system_id)`):
  - Check owned planets in `_owned_planet_ids` whose system has `get_stockpile("fuel") > 0` and `route(fleet -> sys).size() <= jumps_now` (with `jumps_now > 0`).
  - Pick the nearest by hop count (tie-break by lowest `system_id`).
  - Enqueue `MoveFleet(fleet.id, refuel_system_id)` and set `fleet.last_haul_decision = "Refueling: moving to %s for fuel" % system.name`.

### Auto / Manual Control Switching & Manual Load/Unload

#### `SetAutoHaul`
- `enabled == false`:
  - Always succeeds for an existing fleet (even if cargo is aboard or `haul_job` is in `PHASE_DROPOFF`).
  - Clears `fleet.haul_job = {}` (releasing reservations), sets `fleet.auto_haul = false`, removes from `auto_hauler_fleet_ids`, keeps `fleet.cargo` untouched, sets `fleet.last_haul_decision = "Manual control"`.
- `enabled == true`:
  - Sets `fleet.auto_haul = true`, adds to `auto_hauler_fleet_ids`.
  - If the fleet has leftover `fleet.cargo` when re-enabled, `_match_job` skips with `"Skipped: cargo already aboard"` (safe and deterministic; player can unload manually or deliver first).

#### Manual `HaulLoad` and `HaulUnload`
- When `fleet.auto_haul == false`:
  - `HaulLoad(fleet_id, planet_id, resource_id, amount)`:
    - Requires owned planet in `fleet.system_id`, `not fleet.in_transit`, `amount > 0`, `amount <= free_cargo`, `planet.get_stockpile(resource_id) >= amount`.
    - Deducts from planet stockpile, adds to `fleet.cargo`, emits `HaulLoaded`.
    - Manual orders intentionally bypass `keep` and `refuel_reserve` (direct player control).
  - `HaulUnload(fleet_id, planet_id, resource_id, amount)`:
    - Requires owned planet in `fleet.system_id`, `not fleet.in_transit`, `amount > 0`, `int(fleet.cargo.get(resource_id, 0)) >= amount`.
    - Adds to planet stockpile, removes from `fleet.cargo` (erasing key when 0), emits `HaulDelivered` (with `source_planet_id: -1` for manual unload).
- When `fleet.auto_haul == true`:
  - Existing strict active-job validation applies, updated to use `planet.get_commerce_floor(resource_id)` on `HaulLoad`.

### UI Updates (`ui/views/`)
- **`PlanetView` (`ui/views/planet_view.gd`):**
  - Display `Target`, `Keep`, and `Priority` for each configured stock target, plus `Refuel Reserve: <N> fuel`.
  - Controls to set `Target`, `Keep`, `Priority` (`Command.set_stock_target`) and `Refuel Reserve` (`Command.set_refuel_reserve`).
- **`FleetPanel` (`ui/views/fleet_panel.gd`):**
  - Display Auto/Manual mode toggle (`Command.set_auto_haul`), current fuel & jump range, cargo aboard, and last haul decision.
  - When in Manual mode and idle in a system with an owned planet, provide simple manual Load / Unload controls (`Command.haul_load`, `Command.haul_unload`).

There is no minimum shipment size; any positive amount may be shipped, as in Slice 6b.

## 6. Deliverables

- `sim/data/planet.gd`, `sim/core/command.gd`, `sim/core/sim_event.gd`, `sim/core/simulation_engine.gd`
- `sim/systems/hauling_system.gd`, `sim/systems/movement_system.gd`, `sim/systems/economy_system.gd`, `sim/systems/README.md`
- `ui/views/planet_view.gd`, `ui/views/fleet_panel.gd`, `ui/views/event_log_panel.gd`, `ui/main.gd`
- `tests/test_autonomous_logistics.gd`, `tests/test_autonomous_logistics_ui.gd`, and the narrow update to `tests/test_hauling_prototype.gd`
- `docs/slices/09-autonomous-logistics.md`, `docs/ROADMAP.md`, `docs/decisions.md`

## 7. Verification

`tests/test_autonomous_logistics.gd` verifies:

1. **Separate target & keep levels:** Planet A (`target=0, keep=20, stock=60`) exports 40 to Planet B (`target=40, keep=60, stock=0`); Planet A retains 20; neither oscillates. Rejects `keep < target`.
2. **Fuel hauling & Two-tier fuel reserves:**
   - Planet A has `fuel=100, target=20, keep=40, refuel_reserve=80` -> offers at most `20` fuel to haulers, never dipping below `80`.
   - Idle ship at Planet A with low fuel *does* refuel from the `80` reserve down below `80`.
   - Fuel-starved Planet B (`fuel target=40, stock=0`) receives fuel autonomously from a surplus planet.
3. **Fuel-aware routing:**
   - Hauler with insufficient fuel for a job waits (`SKIP_REFUELING`) while refuelling at a local owned planet, then takes the job once fuelled, with zero `OrderRejected` events.
   - Hauler whose tank capacity cannot reach a distant job skips with `SKIP_FUEL`.
   - Idle low-fuel hauler at a fuel-empty colony autonomously moves to a reachable owned planet with fuel to refuel.
4. **Auto <-> Manual switching & manual cargo:**
   - Switching auto -> manual mid-dropoff cancels `haul_job`, releases reservations, preserves `fleet.cargo`, and allows manual `HaulUnload` at an owned planet.
   - Manual `HaulLoad` / `HaulUnload` works on a manual hauler without an active `haul_job`.
5. **Multi-seed end-to-end check:** Player-built `TEST-hauler` (from Orbital Shipyard) autonomously supplies a second owned planet across multiple seeds with zero `SCRIPT ERROR`s.
6. **Determinism & serialization:** `Planet.to_dict()` includes `stock_keep` and `refuel_reserve`; identical seeds produce identical `to_dict()` snapshots.
7. **Repo hygiene:** `PATH="/home/box/.local/bin:$PATH" ./tests/check.sh` passes 100%, zero `SCRIPT ERROR`s, zero personal names, internal metadata, or secrets.

Additional checks cover keep-only resources, rechecking changed floors at assignment and loading, release of reservations, and a 2,000-system galaxy. `tests/test_autonomous_logistics_ui.gd` verifies the planet and fleet controls and event-log formatting.

## 8. Out of scope

- Colony ships / creating new colonies (Slice 10)
- Terran planet type, two-tier discovery, building pause/demolish, recipe grace (Slice 10)
- Distance limits on stock targets, stuck/idle detection, shortage status board (Slice 11)
- Upgradable shipyards & fleet auto-reinforcement (Slice 11)
- Save/load file I/O (Slice 12)
- Basic Graphical UI (Slice 13)
- Autonomous playthrough and balance gate (Slice 14)

## 9. Learning walkthrough

Target and keep create a gap between importing and exporting. A planet asks for goods while it holds less than its target, and offers goods only above its keep level. Between the two, it does neither. For fuel, the export threshold is the larger of keep and the refuel reserve. Ships may still take fuel from that reserve, because the reserve exists for them.

Try this small change: open an owned planet with 80 fuel, choose `fuel`, set Target to 0 and Keep to 20, and set Refuel Reserve to 60. Automatic haulers can then export 20 fuel. You can also switch a hauler to manual mode, load fuel, move the fleet to another owned planet, and unload it.
