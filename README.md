# Imperial Advent — Headless RTS Simulation (Slice 2)

A clean, modular Godot 4.4 GDScript simulation with a fixed-tick loop (`1 tick = 1 game hour`) and deterministic seeded galaxy generation, runnable headlessly from the command line.

## Running Verification

Run the full check (architectural lint, headless import, Slice 1 smoke test, and all `tests/test_*.gd` suites):

```bash
./tests/check.sh
```

Run just the acceptance/unit test suites:

```bash
bash tests/run_tests.sh
```

Run the Slice 1 smoke script directly (after importing):

```bash
godot --headless --path . --import
godot --headless --path . --script res://tests/run_headless.gd
```

Dump a generated galaxy as readable text for any seed (a fresh clone needs the `--import` step before the dump command works):

```bash
godot --headless --path . --import
godot --headless --path . --script res://tools/dump_galaxy.gd -- --seed=42
```

## Folder Responsibilities

- `content/` — Tunable game data definitions in JSON (`resources.json`, `galaxy.json`).
- `sim/core/` — Core simulation loop, state containers, and content loading (`WorldState`, `Command`, `SimEvent`, `SimulationEngine`, `ContentLoader`).
- `sim/data/` — Pure data models (`StarSystem`, `Lane`, `Planet`, `ShipDesign`, `Ship`, `Fleet`).
- `sim/generation/` — Deterministic world generation executed before play begins (`GalaxyGenerator`).
- `sim/systems/` — Stateless system passes executed in fixed phase order (`MovementSystem`, `HeartbeatSystem`).
- `tools/` — Developer CLI/headless utilities (`dump_galaxy.gd`).
- `tests/` — Headless verification scripts (`run_headless.gd`, `check.sh`, `run_tests.sh`, `test_*.gd`).
- `docs/` — Slice specifications and architectural decisions (`decisions.md`, `slices/`).
- `ui/` — *(Future)* Presentation, rendering, audio, and menus. Reads from `sim/` and submits `Command`s.

## Architectural Rules

1. **Simulation and presentation are separate**: Everything under `sim/` uses `RefCounted`, dictionaries, and arrays. No `Node`, `Node2D`, `Control`, rendering, audio, or `ui/` references.
2. **Fixed-tick core**: Advances only in integer ticks (`1 tick = 1 game hour`). No frame `delta` or wall-clock time.
3. **Controlled randomness**: All RNG flows through `WorldState.rng` (`RandomNumberGenerator`). No `randi()`, `randf()`, `shuffle()`, `pick_random()`, `Time`, or `OS` in `sim/`.
4. **Determinism scope**: Same seed and command sequence produce identical state (`to_dict()`) and event logs on the same machine and build. Use `int` for ticks, IDs, and counts.
5. **One world, many views**: Flat integer-keyed registries on `WorldState` (`systems`, `lanes`, `planets`, `ship_designs`, `ships`, `fleets`).
6. **Commands mutate state**: After generation, state changes only through `Command`s.
7. **Activity-scaled ticks**: `step()` work scales with active commands/fleets, not total galaxy size.
8. **Content in `content/`**: Tunable definitions live in JSON under `content/`, separate from GDScript logic in `sim/`.
