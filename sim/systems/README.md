# Simulation Systems & Fixed Phase Order

Each call to `SimulationEngine.step()` advances the simulation by exactly **1 tick (1 game hour)** in a strict, deterministic phase order:

1. **Command Phase (`MovementSystem.apply_command`)**
   - Pops all queued `Command` objects where `target_tick <= state.tick`.
   - Sorts due commands by `(target_tick, sequence_number)`.
   - Validates and applies each command, emitting `FleetDeparted` or `OrderRejected` `SimEvent`s.

2. **Movement Phase (`MovementSystem.step`)**
   - Iterates fleets in ascending integer ID order.
   - Any fleet with `in_transit == true` and `arrival_tick == state.tick` completes its jump, updates `system_id`, clears transit fields, and emits a `FleetArrived` `SimEvent`.

3. **Heartbeat Phase (`HeartbeatSystem.step`)**
   - Draws one integer from `state.rng` (`state.rng.randi()`) and stores it in `state.last_heartbeat_roll`.
   - Guarantees RNG progression is tied strictly to simulation ticks.

4. **Event Recording & Tick Advance**
   - Appends all `SimEvent`s produced in this tick to `state.event_log`.
   - Increments `state.tick += 1` and returns the tick's events.
