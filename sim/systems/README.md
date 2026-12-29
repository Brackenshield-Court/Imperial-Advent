# Simulation Systems & Fixed Phase Order

Each call to `SimulationEngine.step()` advances the simulation by exactly **1 tick (1 game hour)** in a strict, deterministic phase order:

1. **Command Phase (`MovementSystem.apply_command`)**
   - Pops all queued `Command` objects where `target_tick <= state.tick`.
   - Sorts due commands by `(target_tick, sequence_number)`.
   - Uses `Pathfinder` (via `SimulationEngine`'s per-engine route cache) over `StarSystem.lane_ids` to validate and compute routes.
   - Validates and applies each command, emitting `FleetDeparted` (idle fleet starting a journey), `FleetRedirected` (in-transit fleet rerouted after finishing its current jump), or `OrderRejected` `SimEvent`s.

2. **Movement Phase (`MovementSystem.step`)**
   - Iterates only active moving fleet IDs (tracked on `SimulationEngine`, rebuilt from `Fleet.in_transit` when state is set) in ascending integer ID order.
   - When `arrival_tick == state.tick`, moves the fleet to `destination_system_id`:
     - If `remaining_route` is empty, clears route state, removes the fleet from active tracking, and emits `FleetArrived`.
     - Otherwise pops the next hop immediately on the same tick, updates `destination_system_id`, `lane_id`, and `arrival_tick`, and emits a separate `FleetPassedThrough` event (without emitting arrival or departure events).

3. **Heartbeat Phase (`HeartbeatSystem.step`)**
   - Draws one integer from `state.rng` (`state.rng.randi()`) and stores it in `state.last_heartbeat_roll`.
   - Guarantees RNG progression is tied strictly to simulation ticks.

4. **Event Recording & Tick Advance**
   - Appends all `SimEvent`s produced in this tick to `state.event_log`.
   - Increments `state.tick += 1` and returns the tick's events.
