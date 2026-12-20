# Imperial Advent — Headless RTS Simulation (Slice 1)

A clean, modular Godot 4.4 GDScript simulation skeleton with a fixed-tick loop (`1 tick = 1 game hour`) that runs headlessly from the command line.

## Running Verification

```bash
./tests/check.sh
```

Or run the headless script directly (after importing):

```bash
godot --headless --path . --import
godot --headless --path . --script res://tests/run_headless.gd
```

## Folder Responsibilities

- `sim/core/` — Core simulation loop and state containers (`WorldState`, `Command`, `SimEvent`, `SimulationEngine`).
- `sim/data/` — Pure data models (`StarSystem`, `Lane`, `Planet`, `ShipDesign`, `Ship`, `Fleet`).
- `sim/systems/` — Stateless system passes executed in fixed phase order (`MovementSystem`, `HeartbeatSystem`).
- `tests/` — Headless verification scripts (`run_headless.gd`, `check.sh`).
- `ui/` — *(Future)* Presentation, rendering, audio, and menus. Reads from `sim/` and submits `Command`s.

## Architectural Rules

1. **Simulation and presentation are separate**: Everything under `sim/` uses `RefCounted`, dictionaries, and arrays. No `Node`, `Node2D`, `Control`, rendering, audio, or `ui/` references.
2. **Fixed-tick core**: Advances only in integer ticks (`1 tick = 1 game hour`). No frame `delta` or wall-clock time.
3. **Controlled randomness**: All RNG flows through `WorldState.rng` (`RandomNumberGenerator`). No `randi()`, `randf()`, `Time`, or `OS` in `sim/`.
4. **Determinism scope**: Same seed and command sequence produce identical state (`to_dict()`) and event logs on the same machine and build. Use `int` for ticks, IDs, and counts.
5. **One world, many views**: Flat integer-keyed registries on `WorldState` (`systems`, `lanes`, `planets`, `ship_designs`, `ships`, `fleets`).
