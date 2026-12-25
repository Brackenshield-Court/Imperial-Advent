# Slice 2: Seeded Galaxy Generation (Imperial Advent)

## 1. Task and context

Work in this repository. Read `AGENTS.md` first. Use branch `slice-02-galaxy-generation`.

Slice 1 is done: a fixed-tick `SimulationEngine`, `MoveFleet` between directly connected systems, and data classes in `sim/data/`. The test galaxy is hand-built in `tests/run_headless.gd`. This slice adds a generator that builds a galaxy from a seed.

Godot 4.4 (the tests were written against 4.4.1). If it is missing or a different minor version, stop and tell me.

## 2. Before writing code

List the files you will create or change, describe your lane-connection method, state any assumptions, and wait for my OK.

## 3. Objective

`GalaxyGenerator.generate(state, 30)` fills an empty `WorldState` with systems, lanes and planets. The same seed always gives the same galaxy, and the same code must scale to 2,000 systems.

## 4. Rules that apply

- Everything in `AGENTS.md`.
- All randomness comes from `state.rng`. `Array.shuffle()` and `pick_random()` use the global RNG, so they are banned. Shuffle by hand with `state.rng` if needed.
- Generation is not a tick phase. Nothing new may loop over every system during `step()`.
- Generated data is the full truth. Do not add explored or known flags; discovery arrives in Slice 8.
- Existing constructor calls must keep working. Add new constructor parameters at the end, with defaults.
- Do not edit `tests/test_*.gd` to make them pass. If a test looks wrong, stop and tell me.

## 5. Scope and data

### First: two Slice 1 fixes (separate commit)

- `tests/run_headless.gd`: the "different seed" check always passes, because `to_dict()` includes `seed`. Compare something the RNG produces instead, such as `last_heartbeat_roll`.
- `tests/check.sh`: replace each `echo "$X" | grep -q ...` with `grep -q ... <<<"$X"`. With `pipefail`, a pipe can hide a match in large output.

### Content files

These live in a new top-level `content/` folder. (`sim/data/` stays for data classes.)

`content/resources.json`:

```json
{
  "resources": [
    {"id": "titanium_ore", "name": "Titanium Ore", "abundance_weight": 6, "planet_types": ["rocky", "asteroid_belt"], "unlocked_by": ""},
    {"id": "tungsten_ore", "name": "Tungsten Ore", "abundance_weight": 3, "planet_types": ["rocky", "asteroid_belt"], "unlocked_by": ""},
    {"id": "uranium_ore", "name": "Uranium Ore", "abundance_weight": 1, "planet_types": ["rocky", "icy"], "unlocked_by": ""},
    {"id": "volatiles", "name": "Volatiles", "abundance_weight": 4, "planet_types": ["gas_giant", "icy"], "unlocked_by": ""}
  ]
}
```

`content/galaxy.json`: planets per system (1 to 5), maximum lanes per system (5), home resource jump limit (3), distance covered per tick (10) and system spacing.

Load both through `sim/core/content_loader.gd` using `FileAccess`. Godot parses JSON numbers as floats, so convert to `int` where needed. A missing or invalid file must report a clear error.

### Generator: `sim/generation/galaxy_generator.gd`

```gdscript
class_name GalaxyGenerator
extends RefCounted

static func generate(state: WorldState, system_count: int = 30) -> void
```

- IDs run from 1 for systems, lanes and planets.
- Systems have unique names and spread-out 2D positions. The map area grows with `system_count`.
- Lanes: every system is reachable, at most 5 lanes per system, no self-lanes or duplicates. Dead ends are fine. Keep `StarSystem.lane_ids` in step with the lane registry.
- `distance = maxi(1, roundi(a.position.distance_to(b.position)))`
- `travel_ticks = maxi(1, ceili(distance / distance_per_tick))`
- Planets: 1 to 5 per system, each with a unique `orbit_index`, a `planet_type` (`rocky`, `gas_giant`, `icy`, `asteroid_belt`) and a `size` from 1 to 5.
- Deposits: for each resource allowed on the planet's type, the chance is `abundance_weight / 10`. Richness is 1 to 5.
- Home start: set `state.home_system_id`. The home system has `titanium_ore` and `volatiles`. `tungsten_ore` and `uranium_ore` are within 3 jumps. If the rolls miss this, add a deposit or a planet that still obeys the type rules.

### Changes to existing classes

- `sim/data/lane.gd`: add `distance: int`.
- `sim/data/planet.gd`: add `planet_type: String`, `size: int`, `deposits: Dictionary` (resource ID to richness).
- `sim/core/world_state.gd`: add `home_system_id: int`.
- Every new field goes into `to_dict()`.

## 6. Deliverables

- The content files, loader, generator and class changes above
- `tools/dump_galaxy.gd`: a headless script that prints a generated galaxy as readable text and accepts a seed (`godot --headless --script res://tools/dump_galaxy.gd -- --seed=42`)
- `tests/check.sh` also runs `tests/run_tests.sh`
- `README.md` updated for the new folders and commands
- `AGENTS.md` gains these rules: state changes only through commands; player knowledge lives in the sim; work scales with activity, not galaxy size; content lives in `content/`; never weaken a test to make it pass
- `docs/decisions.md` with this slice's decisions

## 7. Verification

- `./tests/check.sh` exits 0, including all four `tests/test_*.gd` files.
- Run the dump tool for two seeds and show me a short excerpt of each.
- Break the home-start guarantee on purpose, show that the tests fail, then revert.

## 8. Out of scope

Pathfinding and multi-hop moves, UI, stockpiles, extraction, refined resources, fuel, discovery, saving.

## 9. Learning walkthrough

Explain in plain English:

- How a seed turns into a galaxy, step by step
- How you guarantee every system is connected
- Why content sits in JSON while logic sits in GDScript

Then give me one small change to make myself (for example, adjust a resource weight and predict the effect), and review it.
