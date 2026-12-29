# Slice 3: Pathfinding and Multi-Hop Orders (Imperial Advent)

## 1. Task and context

Work in this repository. Read `docs/decisions.md` first, then `AGENTS.md` and `docs/ROADMAP.md`. Flag any conflict between those files and this prompt.

Start from an up-to-date `main` with a clean working tree, and use a new branch, `slice-03-pathfinding`. If there are unrelated changes or the branch already exists, tell me first. Commit only to this branch. I will review and merge; do not push or open a pull request without asking me. This repository is public; add no personal or unrelated information.

Slices 1, 2 and 2b are done. `MoveFleet` currently accepts only a directly connected system, and it rejects any new order while the fleet is in transit.

**Environment:** Run `godot --version`; expected output is `4.4.1.stable.official.49a5bc7b6`. If Godot is missing or differs, stop and tell me. Install or download nothing without asking me.

## 2. Before writing code

List the files you will create or change and describe your routing, tie-break, cache, fleet route state and active-fleet tracking. State any conflicts or assumptions, and wait for my OK. You may run existing checks for a baseline, but do not edit files or create the branch before approval.

## 3. Objective

`MoveFleet` sends a fleet to any reachable system along the route with the lowest total `travel_ticks`. The player can redirect a fleet mid-jump; the fleet finishes its current jump first.

## 4. Rules that apply

- Everything in `AGENTS.md` and `docs/decisions.md`. Write acceptance tests before implementation.
- Routing uses no random numbers. State changes only through commands and the resulting movement.
- Each tick, movement work touches only moving fleets. Do not scan every fleet, system or lane per tick. Process moving fleets in ascending fleet ID.
- Keep existing single-hop timing and events: one `FleetDeparted` and one `FleetArrived`, with the same fields.
- Do not edit existing tests except the changes named in section 5. If any other test fails, stop and tell me.

## 5. Scope and data

### Routing

- Find neighbors only through each system's `lane_ids`, in both routing and the existing direct-lane movement lookup. Do not scan the whole lane registry.
- Use Dijkstra or an equivalent algorithm. Minimize total `travel_ticks`, which are positive integers. Break ties by fewer lanes, then by a simple fixed rule based on system or lane IDs that does not depend on insertion order. State that rule in your plan.
- Lanes are bidirectional and do not change after generation.
- **Cache:** keep a simple cache of routes keyed by ordered (origin, destination), owned by each `SimulationEngine`. Do not put it in `WorldState`, `Fleet` or any serialized data, and do not share it globally between engines. Add one simple method to clear it, and clear it if the engine is given a regenerated world. Copy cached routes into fleet state. Bypass the cache whenever the optional exclusion check below is supplied.
- **Later limits:** let the routing function optionally accept a check that can exclude a system or lane, and keep lane cost calculation in one place. Default behavior allows every lane. This is only to leave room for fuel limits and fog of war. Do not build those features or a general framework.

### Fleet state and timing

- Keep `Fleet.destination_system_id`, `lane_id` and `arrival_tick` describing the current jump. Add the remaining route and final destination to `Fleet`, and include every new field in `to_dict()`. Clear route state when the fleet stops.
- Track moving fleets separately so `MovementSystem.step()` visits only them. Each engine must have its own active tracking, rebuildable from serialized fleet data, or itself serialized. Describe your choice in the plan.
- On the tick a jump ends, start the next jump immediately. A route taking 3 + 2 + 4 ticks arrives 9 ticks after departure. This also applies when a redirected fleet starts its new route.

### Events

- Emit `FleetDeparted` once, when a fleet starts a journey from idle.
- Emit a new, separate `FleetPassedThrough` event at each intermediate system, including the fleet, the system passed, the next system and the tick. Do not also emit departure or arrival events there, so pass-throughs can be filtered out later.
- Emit `FleetArrived` only at the final destination.
- Emit a new `FleetRedirected` event when a mid-jump order is accepted, so every accepted command still produces one command event.
- Keep `OrderRejected`; use a clear reason for an unreachable destination instead of "No direct lane".

### Edge cases

- **Invalid or unreachable:** unknown fleet, missing or unknown destination, a fleet whose current system does not exist, or no route: reject and leave the fleet unchanged. If the fleet is mid-jump, keep its old route and timing exactly.
- **Same system:** an idle fleet ordered to its current system is still rejected.
- **Mid-jump reroute:** validate and compute the new route immediately, starting from the system where the current jump ends. If valid, finish the current jump with its original timing, then follow the new route.
- **Repeated orders:** the latest valid order replaces any earlier reroute. Repeating the same final destination mid-jump keeps the same route and timing. Several commands in one tick follow the existing command order.
- **Order to the end of the current jump:** accept it; the fleet finishes that jump, emits `FleetArrived`, and stops. This cancels the rest of the route.
- **Order back to the system just left:** finish the current jump, then return to that system by the best route.
- **Order on the arrival tick:** commands run before movement, so treat an order on the tick a jump ends like any other mid-jump order. The fleet ends the jump and applies the new route on that same tick.

### Lane density

Set `extra_lane_chance` to `0.05` in `content/galaxy.json`, and change the loader default in `sim/core/content_loader.gd` to `0.05`. Nothing else in generation changes.

### Authorized changes to existing tests

No existing test depends on `0.35`. The following depend on single-hop movement or on lanes missing from `lane_ids`. Only these changes are authorized:

1. `tests/test_sim_core.gd`, `_engine()`: fill each system's `lane_ids` for lanes 1 and 2. In `_test_sequence_order()`, also add lane 3 to the relevant systems.
2. `tests/test_sim_core.gd`, `_test_rejections()`: change the "no direct lane" case into an unreachable case by adding an isolated system 4 and ordering the fleet there.
3. `tests/test_sim_core.gd`, `_test_sequence_order()`: the later command is now an accepted reroute. Expect `FleetDeparted` followed by `FleetRedirected`, and add checks that the fleet finishes its jump to system 2 before continuing to system 3.
4. `tests/run_headless.gd`, `_run_scenario()`: change the mid-transit order at tick 1 from system 3 to nonexistent system 99, and update its comment. This preserves the test's intent of an invalid order while the fleet continues to system 2.

### Acceptance criteria

Put these in a new `tests/test_pathfinding.gd`:

- A route may take more jumps if its total travel time is lower. Equal-cost routes prefer fewer lanes and follow the tie-break, regardless of insertion order.
- A fleet crosses at least three systems with exact total timing and the correct departure, pass-through and arrival events.
- Every edge case above behaves as described, and a rejected order changes nothing.
- `Fleet.to_dict()` contains the route both during travel and mid-jump after a reroute, and clears it on arrival.
- A repeated route uses the cache, returns the same route, and the cache is absent from world serialization. Two engines do not share cached routes.
- An idle fleet remains idle, and fleets arriving on the same tick are processed in fleet ID order.
- The lane-density setting loaded from `content/galaxy.json` is `0.05`.
- **Performance:** on a generated 2,000-system galaxy, 20 uncached routes and 20 cached repeats finish within 5 seconds combined. Add about 1,000 idle fleets and one moving fleet and confirm timing remains correct. Report the times.

### Documentation

Append these entries to `docs/decisions.md` as normal Markdown without the `>` quote markers, keeping earlier entries unchanged:

> ## Decisions of 2026-12-29 (Slice 3 pathfinding)
>
> 1. **Lane density**
>    - Decided by the project owner, 2026-12-29.
>    - `extra_lane_chance` and its loader default are `0.05`.
>    - Supersedes: `0.35` in Slice 2 decision 2, and resolves the open lane-density question.
> 2. **Route selection**
>    - Decided by the project owner, 2026-12-29.
>    - Routes use the lowest total `travel_ticks`, with a deterministic tie-break.
>    - Implementation detail: break ties by fewer lanes, then by a fixed rule based on IDs.
>    - Routing should leave a small place for fuel limits and fog-of-war restrictions later, without building them now.
>    - Supersedes: single-hop-only movement.
> 3. **Movement events**
>    - Decided by the project owner, 2026-12-29.
>    - Log departure and final arrival. Intermediate systems emit a separate `FleetPassedThrough` event.
>    - Supersedes: nothing.
> 4. **Rerouting**
>    - Decided by the project owner, 2026-12-29.
>    - A fleet given a new order mid-jump finishes its current jump, then follows the new route.
>    - Supersedes: rejecting all orders while a fleet is in transit. Confirms Slice 2b decision 2.

Edit `docs/ROADMAP.md` only as follows:

- In Decided design, change the lane-density sentence to: "Lane density is `extra_lane_chance` 0.05."
- Mark Slice 2b as done in its heading.
- Replace the first bullet of Slice 3 with: "Route with the lowest total `travel_ticks`, cached outside world state, with a deterministic tie-break. Log departure, final arrival, and separate pass-through events."
- Remove the Lane density bullet from Open questions.

## 6. Deliverables

- Routing, cache, movement, fleet serialization and event changes
- Lane-density change
- New pathfinding tests and only the authorized existing-test changes
- Decision log and roadmap updates, plus short updates to `sim/systems/README.md` for the new movement events and active-fleet tracking
- This prompt saved as `docs/slices/03-pathfinding.md`

## 7. Verification

- Show that the new acceptance tests fail before implementation, without hiding script errors in existing tests.
- `./tests/check.sh` exits 0 with `All checks passed.` and no `SCRIPT ERROR`.
- Temporarily make routing choose by fewest lanes only, or add a one-tick delay between hops; show that the new tests fail, then revert.
- Show a short event log for one multi-hop journey and one mid-jump reroute, and report the performance times.
- Show the final diff summary and confirm it contains no temporary changes.

## 8. Out of scope

Fuel, fog of war, UI, hauling, saves and loading, changing lanes during play, fleet splitting, and other new mechanics.

## 9. Learning walkthrough

Explain briefly in plain English why the fastest route can use more lanes, how the cache can give the same route without changing game state, and what happens on the tick between two hops.

Then give me one small change to make myself in a scratch copy of the pathfinding test: build systems 1 to 4 with lanes 1–2 (2 ticks), 2–4 (2), 1–3 (2), 3–4 (2) and 1–4 (6). Predict the route, change lane 1–3 to 1 tick, and predict again. Review my predictions and results.
