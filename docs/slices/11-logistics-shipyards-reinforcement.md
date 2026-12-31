# Slice 11: Logistics at Scale, Status Board, Upgradable Shipyards & Fleet Auto-Reinforcement

**Baseline:** `main` after Slice 10

## 1. Objective

Complete logistics at scale and lock the remaining pre-Save/Load schema features so Slice 12 (Save/Load) serializes a complete, stable data model with zero planned save-breaking migrations:

1. **Distance limits** on stock targets (`stock_max_jumps`), **stuck/idle hauler detection**, a **Logistics Status Board** explaining every shortage, and a **2,000-system logistics scale test**.
2. **2-Axis Upgradable Shipyards:** Upgrade **Slipways** (`1 -> 4` parallel ship builds) and **Hull Scale Tier** (`1 Small -> 2 Medium -> 3 Large -> 4 Capital`), plus a Tier-3 Large test class (`TEST-freighter`).
3. **Fleet Templates, Auto-Reinforcement & Fleet Merge:** Set target ship counts per class on a fleet, toggle Auto-Reinforce to automatically queue missing ships at the nearest capable, funded shipyard via `Command`, and have completed replacements autonomously fly to and merge into the parent fleet.

**Done when:** Every shortage is explained on the status board, stuck haulers are flagged deterministically, a 2,000-system logistics scale run stays well within budget, shipyards upgrade slipways and hull scale tiers cleanly, and a fleet with auto-reinforcement builds and merges replacements automatically.

## 2. Part A — Logistics at Scale & Status Board

### 2.1 Distance limits (`Planet.stock_max_jumps`)

- `Planet.stock_max_jumps` maps `resource_id -> int`; `0` means unlimited and `> 0` is the maximum hops from the source system to the destination system. It is serialized in sorted key order.
- `Command.set_stock_target(..., p_keep = -1, p_max_jumps = -1)` stores an explicit non-negative limit and reports the resulting `"max_jumps"` in `StockTargetSet`. When `max_jumps` is omitted or negative, the stored limit is kept (unlimited if none was stored). Only an explicit `0` sets the limit back to unlimited.
- `HaulingSystem` matching and `HaulAssign` skip or reject offers whose source-to-destination hops exceed the destination's limit for that resource.

### 2.2 Stuck and idle hauler detection

- `Fleet.idle_ticks` and `Fleet.stuck_reason` are serialized.
- `HaulingSystem.STUCK_THRESHOLD_TICKS = 12`.
- A hauler in transit, with a pending command, or that enqueues `HaulAssign`, `MoveFleet`, `HaulLoad`, or `HaulUnload` resets `idle_ticks` and `stuck_reason`. Otherwise `idle_ticks` increases by one.
- When `idle_ticks >= 12` and the last decision is neither empty nor `Skipped: no unmet stock targets`, and `stuck_reason` differs from the last decision, the hauler records that decision as `stuck_reason` and emits `HaulerStuck` with `fleet_id`, `system_id`, `idle_ticks`, and `reason`. Each blocking reason is reported once.

### 2.3 Logistics status board (`HaulingSystem.build_status_board`)

Read-only query returning:

- `shortages`: every owned planet and resource with `stock < target`, with `planet_id`, `planet_name`, `system_id`, `resource_id`, `stock`, `target`, `priority`, `max_jumps`, `in_transit_in`, `unmet_deficit`, and `starvation_reason`.
- Reason ladder, first match wins:
  1. `unmet_deficit <= 0`: "Covered by in-transit haulers"
  2. No owned planet has surplus: "No surplus offered anywhere"
  3. Every surplus planet is beyond `max_jumps`: "Surplus exceeds max jump limit (%d hops)"
  4. No remaining surplus planet has a route to the destination: "No reachable route from surplus planets"
  5. No auto-haulers: "No auto-haulers available"
  6. No auto-hauler's full-tank range covers both legs to a reachable surplus planet: "Auto-haulers lack fuel range"
  7. Otherwise: "Waiting for auto-haulers (busy or refuelling)"
- `assignments`: active haul jobs with fleet, resource, amount, source, destination, and phase.
- `haulers`: every auto-hauler with status `active`, `idle`, or `stuck`, idle ticks, last decision, and stuck reason.

## 3. Part B — 2-Axis Upgradable Shipyards

### 3.1 Hull scale tiers

- `1 = Small`, `2 = Medium`, `3 = Large`, `4 = Capital`.
- `ShipDesign.hull_scale` defaults to 1, is loaded from `content/ship_classes.json` (default 1 when omitted, validated to 1..4), and is serialized.
- `TEST-scout` and `TEST-hauler` are scale 1; `TEST-outpost` and `TEST-colony` are scale 2.
- New `TEST-freighter`: large tier-3 hauler, hull 220, speed 0.85, cargo 120, fuel 72, burn 8, cost 80 titanium, 35 tungsten, 8 hull parts, 30 build ticks.

### 3.2 Shipyard state and upgrades

- `BuildingInstance.slipways` (default 1, max 4) and `BuildingInstance.max_hull_scale` (default 2, max 4), both serialized.
- `UpgradeShipyard` (`planet_id`, `building_instance_id`, `upgrade_type` of `slipway` or `hull_scale`) requires an owned planet, an existing unpaused shipyard, and a tier below the cap.
  - Slipway cost: 40 titanium, 15 tungsten, 2 hull parts, times current slipways.
  - Hull scale cost: 60 titanium, 25 tungsten, 4 hull parts, times current max hull scale.
  - Costs are deducted atomically. Success emits `ShipyardUpgraded`.
- `QueueShip` requires a shipyard on the planet whose `max_hull_scale` is at least the design's hull scale, and accepts an optional reinforcement fleet id.
- Each active, powered, unpaused shipyard contributes its slipways as parallel slots. Slots are assigned greedily from the front of the queue, at most one per queued ship per tick, and only to ships within that yard's hull scale. A ship above every yard's scale waits without blocking later ships that fit.

## 4. Part C — Fleet Templates, Auto-Reinforcement & Fleet Merge

### 4.1 Data model

- `Fleet.target_composition` (`class_id -> int`, serialized sorted), `Fleet.auto_reinforce` (default false), and `Fleet.reinforce_target_fleet_id` (default -1), and `Fleet.reinforce_status` (default "").
- `ShipConstructionItem.reinforce_fleet_id` (default -1). A completed reinforcement ship spawns a fleet with that target and `auto_haul = false`.

### 4.2 Commands and events

- `SetFleetTemplate` (`fleet_id`, `class_id`, `target_count >= 0`) emits `FleetTemplateSet`; count 0 removes the entry.
- `SetAutoReinforce` (`fleet_id`, `enabled`) emits `AutoReinforceChanged`.
- `MergeFleets` (`source_fleet_id`, `target_fleet_id`) requires two different existing fleets, both idle, in the same system. Ships and cargo move to the target, the source is removed from the world and engine tracking, and `FleetsMerged` is emitted. It is rejected when either fleet has an active haul job or is surveying. The merged fleet keeps the target fleet's `auto_haul` setting, and replacements aimed at the removed fleet are redirected to the surviving fleet.
- `Command.queue_ship(..., p_reinforce_fleet_id = -1)`.

### 4.3 ReinforcementSystem

`SimulationEngine` tracks `_auto_reinforce_fleet_ids` and `_reinforcing_fleet_ids`, rebuilt in `set_state()`. Newly completed reinforcement fleets are registered from `ShipCompleted` events.

1. For each auto-reinforce fleet in ID order, count ships of each template class in the fleet, queued reinforcement items on owned planets, pending reinforcement `QueueShip` commands, and existing replacement fleets aimed at it. For each missing slot, queue one `QueueShip` at the nearest owned planet (by hops, then lowest planet id) with an active unpaused shipyard of sufficient hull scale and enough stock after earlier orders in the same tick.
2. For each idle replacement fleet without pending commands: if its target no longer exists, clear the link and stop tracking. If it shares the target's system and the target is idle and can merge, queue `MergeFleets`. Otherwise aim for the target's destination if the target is in transit, or its system otherwise, and queue `MoveFleet` when current fuel covers the route.
   - If current fuel does not cover the route and the replacement can refuel locally toward a feasible next leg, it waits to refuel.
   - If no local fuel is available, it moves to the farthest system on the route with owned fuel within its current range, and continues over multiple legs.
   - If it cannot make progress, `reinforce_status` becomes `Stranded: route exceeds fuel range` and one `ReinforcementStranded` event is emitted. FleetPanel shows this status. Stranded replacements do not count toward the template. The status clears if the replacement can progress again.
   - Automatic orders only use shipyards from which a newly built ship can reach the parent, directly or through owned fuel stops along the route, so an unreachable yard does not repeatedly build stranded ships.

## 5. UI

- `LogisticsBoardView`, opened from the Logistics button, shows shortages with starvation reasons, active assignments, and auto-hauler health.
- `PlanetView` adds Max Jumps to stock targets and shows each shipyard's slipways and max scale tier with +1 Slipway and +1 Scale Tier buttons.
- `FleetPanel` shows template counts, a Set Template control, an Auto-Reinforce toggle, and a Merge control listing other idle fleets in the same system. It also shows the reinforcement status.
- `ShipClassesView` shows hull scale. `EventLogPanel` formats `HaulerStuck`, `ShipyardUpgraded`, `FleetTemplateSet`, `AutoReinforceChanged`, and `FleetsMerged`.

## 6. Acceptance

1. A destination with `max_jumps = 1` ignores surplus two hops away and the board reports "Surplus exceeds max jump limit (1 hops)"; raising the limit to 2 or 0 delivers the cargo.
2. A hauler blocked for 12 ticks emits `HaulerStuck` once and shows `stuck` on the board; every ladder reason is covered.
3. A 2,000-system galaxy with 20 owned planets and 15 auto-haulers runs 500 ticks well within the 5,000 ms budget.
4. A fresh shipyard rejects `TEST-freighter`; upgrading hull scale to 3 allows it; two slipways finish two queued ships in about half the ticks.
5. A one-scout fleet with template `TEST-scout: 2` and auto-reinforce enabled receives a replacement built at the nearest shipyard, which flies to it and merges, with no manual orders.
6. All new fields appear in `to_dict()`, and the full check suite passes.

## 7. Earlier tests updated

- `tests/test_ship_classes.gd`: class counts change from four to five because `TEST-freighter` is added, and the expected class definitions include `hull_scale`.
- `tests/test_shipyards_and_refuelling.gd`: the queue selector count changes from four to five; `ShipConstructionItem` serialization includes `reinforce_fleet_id`; the two-shipyard FIFO assertions now expect both queued ships to advance in parallel, as Slice 11 specifies.

## 8. Review fixes

- `SetStockTarget` preserves the stored jump limit when `max_jumps` is omitted or negative; only `0` restores unlimited delivery.
- PlanetView shows `(paused)` beside the scale tier of a paused shipyard. A paused shipyard still accepts ship orders.
- Replacements that cannot finish a route on their current fuel wait for local refuelling or travel between owned fuel stops. A replacement that cannot progress is marked stranded, reported once, and excluded from template counts.
- `MergeFleets` rejects fleets with an active haul job or an active survey. Automatic replacements wait until such a target becomes available.
- A post-MVP note marks the loop that counts queued reinforcements for indexing by fleet ID.

### Tests added or updated for review fixes

- `tests/test_slice11_logistics_shipyards_reinforcement.gd`: the earlier negative `max_jumps` check now expects the stored limit to be preserved. New checks cover preserving a limit of 2 when a later order omits `max_jumps`, explicit `0`, refuelling in place, multi-leg catch-up, stranding with a single event and a new order from a reachable yard, merge rejection for haul jobs and surveys on either fleet, preservation of the target's `auto_haul`, redirection of replacements, and the paused shipyard label.
- The earlier fuel-fallback test turns off auto-reinforcement after its replacement spawns, so that it continues to follow a single replacement.
