# Simulation Systems & Fixed Phase Order

Each call to `SimulationEngine.step()` advances the simulation by exactly **1 tick (1 game hour)** in a strict, deterministic phase order:

1. **Command Phase (`MovementSystem.apply_command`, `EconomySystem` building commands, `HaulingSystem` commands, `ReinforcementSystem` commands)**
   - Pops all queued `Command` objects where `target_tick <= state.tick`.
   - Sorts due commands by `(target_tick, sequence_number)`.
   - Uses `Pathfinder` (via `SimulationEngine`'s per-engine route cache) over `StarSystem.lane_ids` to validate and compute routes.
   - Validates and applies each command, emitting `FleetDeparted` (idle fleet starting a journey), `FleetRedirected` (in-transit fleet rerouted after finishing its current jump), or `OrderRejected` `SimEvent`s.
   - `PlaceBuilding` validates ownership, planet type, free planetary or orbital slots, and required deposits. Success adds a building, registers the planet in `SimulationEngine._active_planet_ids`, and emits `BuildingPlaced`; failure emits `OrderRejected`. Slice 5's `PlaceBuilding` remains available and places buildings immediately and free of charge.
   - `QueueBuilding` performs the same placement checks, deducts the building's cost atomically from the local stockpile, appends a `ConstructionItem`, registers the planet as active, and emits `ConstructionQueued`. Queued items reserve their slots immediately.
   - `SetBuildingRecipe` changes a building to a compatible recipe, resets its current production cycle, and emits `RecipeChanged`. Invalid requests emit `OrderRejected`.

   - `QueueShip` validates ownership, a completed shipyard, a known ship class, and local stock. It pays the full cost, appends to the planet's ship queue, and emits `ShipQueued`. Invalid orders emit `OrderRejected`.
   - `MoveFleet` rejects routes that any fuel-using ship cannot finish. A reroute checks only the new hops after the current jump.
   - `ColonizePlanet` validates an idle fleet in the planet's system, a surveyed system (when empire knowledge is initialized), and a matching colony or outpost ship. It claims or upgrades the planet, delivers starter supplies and fleet cargo, places a free solar array when possible, consumes the ship, registers the planet as owned and active, and emits `PlanetColonized`.
   - `SetBuildingPaused` pauses or resumes a building on an owned planet and recomputes energy. `DemolishBuilding` removes a building without refund and frees its slot. Both emit their own events.
   - `SetBuildingRecipe` refunds reserved inputs when switching to a different recipe within 2 ticks of the cycle start, and reports `refunded` in `RecipeChanged`.
   - On an outpost, `PlaceBuilding` and `QueueBuilding` reject non-extractor planetary buildings.
   - `SurveySystem` validates an idle fleet with a scout ship that is not already surveying, in a system below `surveyed`. Success starts a 4-tick survey and emits `SurveyStarted`; failure emits `OrderRejected`. An accepted `MoveFleet` cancels a survey in progress.

2. **Movement Phase (`MovementSystem.step`)**
   - Iterates only active moving fleet IDs (tracked on `SimulationEngine`, rebuilt from `Fleet.in_transit` when state is set) in ascending integer ID order.
   - When `arrival_tick == state.tick`, moves the fleet to `destination_system_id`:
     - If `remaining_route` is empty, clears route state, removes the fleet from active tracking, and emits `FleetArrived`.
     - Otherwise pops the next hop immediately on the same tick, updates `destination_system_id`, `lane_id`, and `arrival_tick`, and emits a separate `FleetPassedThrough` event (without emitting arrival or departure events).

   - Every hop departure deducts each ship's fuel burn per jump. Ships whose design burns no fuel are unchanged.

   - After movement, each `FleetArrived` raises the arrived system to at least `explored` (`SystemExplored`) and its direct lane neighbors to at least `known` (`SystemDiscovered`, sorted neighbor IDs). Worlds without initialized empire knowledge skip this.

   **Exploration Phase (`ExplorationSystem.step`):** visits only `_surveying_fleet_ids` in ascending order. Each surveying fleet's counter decreases by one; at zero the fleet leaves tracking, its system becomes `surveyed`, its neighbors become at least `known`, and `SystemSurveyed` is emitted.

3. **Economy Phase (`EconomySystem.step`)**
   - Iterates only `_active_planet_ids` (planets with at least one building, construction queue item, or ship queue item, rebuilt in `set_state()`) in ascending integer ID order.
   - Advances the front construction item by one tick. On completion, creates the building with its default recipe and emits `ConstructionCompleted`.
   - At the end of each 24 elapsed ticks, deducts daily upkeep atomically from the planet stockpile. Buildings stalled for missing upkeep retry each tick.
   - Paused buildings are skipped by upkeep, energy, extraction, production, and ship construction.
   - Recomputes instantaneous local energy. If demand exceeds production, all energy-consuming buildings stall.
   - Active extractors add `base_output_per_tick * deposit richness` to the local stockpile. Status transitions emit `BuildingStalled` or `BuildingResumed`.
   - In building order, production buildings reserve all recipe inputs at the start of a cycle. If any input is missing, they stall with `missing_inputs` without deducting anything and retry on later ticks.
   - Each active production tick advances the cycle; after the recipe's ticks, all outputs are added to the local stockpile. Brownouts and missing upkeep never charge reserved inputs twice.

   - `SetStockTarget` sets an owned planet's target, keep level, and priority for a resource. If keep is omitted, it equals the target. Keep must not be lower than target.
   - `SetRefuelReserve` sets an owned planet's non-negative fuel reserve and emits `RefuelReserveSet`.
   - Commercial exports leave at least the keep level. For fuel, they leave at least the larger of keep and the refuel reserve.
   - `SetAutoHaul` enables or disables automatic hauling and updates the fleet index. Disabling is allowed at any time: it clears the job and its reservations but keeps cargo aboard.
   - `HaulAssign` revalidates capacity, routes, fuel range, surplus, demand, and reservations before assigning a job.
   - `HaulLoad` transfers goods from the source planet to fleet cargo. `HaulUnload` transfers cargo to the destination and completes the job. A manual fleet that is not in transit can load or unload at any owned planet in its system; manual loading bypasses keep and refuel reserve. Invalid hauling commands emit `OrderRejected` without changing goods.

   - After energy balance, an owned planet with an active, powered shipyard advances the first item in its ship queue. A brownout or stalled shipyard pauses it. Completion spawns a fully fuelled ship in a new fleet and emits `ShipCompleted`; new haulers are registered as automatic haulers.
   - **Refuelling (`EconomySystem.step_refuelling`):** visits only idle fleets tracked in `SimulationEngine._idle_fleet_ids`, in ascending order. Each ship takes up to 20 fuel per tick from local owned planets, in ascending planet ID order, and emits `ShipRefueled`. Ships may use all local fuel down to zero, including the refuel reserve.

4. **Hauling Phase (`HaulingSystem.step`)**
   - Iterates only `_auto_hauler_fleet_ids` in ascending ID order and considers only `_owned_planet_ids`. Both indexes are rebuilt in `set_state()`.
   - Sorts requests by priority descending, remaining deficit descending, planet ID, and resource ID. Sorts offers by remaining surplus descending and planet ID.
   - Inbound jobs reserve destination demand. Jobs awaiting pickup reserve source surplus; loading removes the source reservation because the goods have already left that planet. Queued assignments are included.
   - Queues `HaulAssign`, `MoveFleet`, `HaulLoad`, and `HaulUnload` for the next tick while avoiding duplicate pending orders.
   - Records `last_haul_decision` and emits `HaulSkipped` only when a skip decision changes.
   - Checks fuel for both the trip to pickup and the trip to delivery, allowing for refuelling at the source. A hauler that can refuel locally waits instead of queueing a move that would be rejected. Routes beyond range skip with `Skipped: insufficient fuel for route`.
   - An idle hauler blocked by fuel travels to the nearest reachable owned system with fuel, choosing the lowest system ID on ties.

5. **Heartbeat Phase (`HeartbeatSystem.step`)**
   - Draws one integer from `state.rng` (`state.rng.randi()`) and stores it in `state.last_heartbeat_roll`.
   - Guarantees RNG progression is tied strictly to simulation ticks.

6. **Event Recording & Tick Advance**
   - Appends all `SimEvent`s produced in this tick to `state.event_log`.
   - Increments `state.tick += 1` and returns the tick's events.


## Slice 11 additions

- `SetStockTarget` accepts `max_jumps` (0 = unlimited) and stores it in `Planet.stock_max_jumps`. Haul matching and assignment skip supply routes longer than the destination limit.
- After planning, `HaulingSystem` tracks `Fleet.idle_ticks`. A hauler blocked for 12 ticks emits `HaulerStuck` once per blocking reason. `HaulingSystem.build_status_board` returns shortages with starvation reasons, active assignments, and auto-hauler health without mutating state.
- `UpgradeShipyard` raises a shipyard's `slipways` or `max_hull_scale` (caps 4) for a stock cost. `QueueShip` checks hull scale. Ship construction advances up to as many queued ships per tick as the active slipways provide, skipping ships above a yard's hull scale.
- `SetFleetTemplate`, `SetAutoReinforce`, and `MergeFleets` are handled by `ReinforcementSystem`.
- **Reinforcement phase (`ReinforcementSystem.step`)**, after hauling: visits `_auto_reinforce_fleet_ids` and `_reinforcing_fleet_ids` in ascending ID order. It queues missing template ships at the nearest capable funded owned shipyard that can deliver to the parent, and sends completed replacements to merge into their parent fleet, using owned fuel stops for long routes. A replacement that cannot progress emits `ReinforcementStranded` and no longer counts toward the template.
