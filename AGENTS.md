# Agent & Development Guidelines

This repository implements a deterministic, headless-capable Godot 4.4 RTS simulation. Follow these rules strictly in all future slices:

1. **Strict Separation (`sim/` vs `ui/`)**
   - Everything under `sim/` MUST extend `RefCounted` (or be pure data). Never extend `Node`, `Node2D`, `Control`, or any scene-tree/rendering/audio class in `sim/`.
   - Never reference `ui/` from `sim/`. Future UI in `ui/` reads `WorldState` / `SimEvent`s and enqueues `Command`s into `SimulationEngine`.

2. **Fixed-Tick Determinism**
   - `1 tick = 1 game hour` (integer ticks only). Never use frame `delta`, `Time`, or `OS` in `sim/`.
   - All randomness MUST use `WorldState.rng` (`RandomNumberGenerator`). Never call global `randi()` or `randf()` in `sim/`.
   - Iterate dictionary keys in sorted order (`keys.sort()`) whenever order affects state or events.
   - Use `int` for ticks, IDs, and counts; `float` is allowed for continuous stats (hull, speed, coordinates).

3. **Static Typing & Serialization**
   - Use explicit static types on all variables, parameters, and return types.
   - Every state/data class in `sim/` must implement `to_dict() -> Dictionary`.

4. **Verification Gate**
   - Always run `./tests/check.sh` and ensure it exits `0` with a final `PASS` line and zero `SCRIPT ERROR`s before committing.
   - Never weaken, skip, or edit a test to make broken code pass. If a test looks wrong, stop and report it.

5. **State & Knowledge Discipline**
   - Game state changes only through validated `Command`s processed by `SimulationEngine` (except initial world generation before play starts).
   - Player knowledge (discovery, intel, known objects) lives in `sim/`, never in `ui/`. Generated world state holds full truth without ad-hoc explored flags until the discovery slice.

6. **Scale & Content Separation**
   - Per-tick simulation work scales with active entities/events, never with total galaxy size. Generation is not a tick phase.
   - Data definitions and tunable content live in `content/` (JSON), loaded via `ContentLoader`; simulation logic lives in GDScript under `sim/`.

7. **Decisions, Installation & Test Order**
   - Read `docs/decisions.md` and `docs/ROADMAP.md` before starting any slice. Flag conflicts with the current task to the project owner and wait for an answer.
   - Install or download nothing without asking the project owner.
   - Write acceptance tests before writing the code they test.
