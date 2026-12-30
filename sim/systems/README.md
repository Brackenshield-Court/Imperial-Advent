# Simulation Systems & Fixed Phase Order

Each call to `SimulationEngine.step()` advances the simulation by exactly **1 tick (1 game hour)** in a strict, deterministic phase order:

1. **Command Phase (`MovementSystem.apply_command`, `EconomySystem` building commands)**
   - Pops all queued `Command` objects where `target_tick <= state.tick`.
   - Sorts due commands by `(target_tick, sequence_number)`.
   - Uses `Pathfinder` (via `SimulationEngine`'s per-engine route cache) over `StarSystem.lane_ids` to validate and compute routes.
   - Validates and applies each command, emitting `FleetDeparted` (idle fleet starting a journey), `FleetRedirected` (in-transit fleet rerouted after finishing its current jump), or `OrderRejected` `SimEvent`s.
   - `PlaceBuilding` validates ownership, planet type, free planetary or orbital slots, and required deposits. Success adds a building, registers the planet in `SimulationEngine._active_planet_ids`, and emits `BuildingPlaced`; failure emits `OrderRejected`. Slice 5's `PlaceBuilding` remains available and places buildings immediately and free of charge.
   - `QueueBuilding` performs the same placement checks, deducts the building's cost atomically from the local stockpile, appends a `ConstructionItem`, registers the planet as active, and emits `ConstructionQueued`. Queued items reserve their slots immediately.
   - `SetBuildingRecipe` changes a building to a compatible recipe, resets its current production cycle, and emits `RecipeChanged`. Invalid requests emit `OrderRejected`.

2. **Movement Phase (`MovementSystem.step`)**
   - Iterates only active moving fleet IDs (tracked on `SimulationEngine`, rebuilt from `Fleet.in_transit` when state is set) in ascending integer ID order.
   - When `arrival_tick == state.tick`, moves the fleet to `destination_system_id`:
     - If `remaining_route` is empty, clears route state, removes the fleet from active tracking, and emits `FleetArrived`.
     - Otherwise pops the next hop immediately on the same tick, updates `destination_system_id`, `lane_id`, and `arrival_tick`, and emits a separate `FleetPassedThrough` event (without emitting arrival or departure events).

3. **Economy Phase (`EconomySystem.step`)**
   - Iterates only `_active_planet_ids` (planets with at least one building or construction queue item, rebuilt in `set_state()`) in ascending integer ID order.
   - Advances the front construction item by one tick. On completion, creates the building with its default recipe and emits `ConstructionCompleted`.
   - At the end of each 24 elapsed ticks, deducts daily upkeep atomically from the planet stockpile. Buildings stalled for missing upkeep retry each tick.
   - Recomputes instantaneous local energy. If demand exceeds production, all energy-consuming buildings stall.
   - Active extractors add `base_output_per_tick * deposit richness` to the local stockpile. Status transitions emit `BuildingStalled` or `BuildingResumed`.
   - In building order, production buildings reserve all recipe inputs at the start of a cycle. If any input is missing, they stall with `missing_inputs` without deducting anything and retry on later ticks.
   - Each active production tick advances the cycle; after the recipe's ticks, all outputs are added to the local stockpile. Brownouts and missing upkeep never charge reserved inputs twice.

4. **Heartbeat Phase (`HeartbeatSystem.step`)**
   - Draws one integer from `state.rng` (`state.rng.randi()`) and stores it in `state.last_heartbeat_roll`.
   - Guarantees RNG progression is tied strictly to simulation ticks.

5. **Event Recording & Tick Advance**
   - Appends all `SimEvent`s produced in this tick to `state.event_log`.
   - Increments `state.tick += 1` and returns the tick's events.
