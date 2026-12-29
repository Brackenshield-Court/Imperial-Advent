# Architectural & Design Decisions

## Slice 2 — Seeded Galaxy Generation

1. **Spatial hash grid for placement and candidate edges**
   - System coordinates are placed with minimum spacing enforced through a uniform spatial hash grid (`cell_size = min_system_distance`), keeping map area proportional to `system_count` (`side = maxf(min_dist * 4.0, sqrt(system_count) * min_dist * map_density_scale)`).
   - Candidate hyperlanes are collected from expanding rings around each system's grid cell (~12 nearest neighbors + 1 safety ring) instead of generating all `N*(N-1)/2` pairs, keeping generation fast at 2,000+ systems.

2. **Degree-bounded spanning tree + fallback bridge + optional loops**
   - Phase 1 runs Kruskal's algorithm with Union-Find over sorted local candidate edges, respecting `max_lanes_per_system` (5).
   - If any disconnected component remains after local candidates are exhausted, a fallback loop bridges the smallest remaining component to the closest free-slot node in another component. Because every tree of size ≥ 2 has at least two leaves (degree 1 < 5) and singletons have degree 0 < 5, connectivity within degree 5 is always achievable.
   - Phase 2 adds optional non-tree chords with probability `extra_lane_chance` (`0.35` in `content/galaxy.json`) for loops and alternate routes while keeping dead ends natural.

3. **Content definitions in `content/`, loaded via `ContentLoader`**
   - Tunable galaxy parameters (`content/galaxy.json`) and resource tables (`content/resources.json`) are stored as JSON under `content/` rather than hard-coded in GDScript so balance tweaks require no code changes.
   - `sim/core/content_loader.gd` reads JSON with `FileAccess` (compatible with headless mode and exports), validates required keys and bounds, and explicitly casts JSON float numbers to `int` where needed.

4. **Floating-point division for lane travel ticks**
   - `distance = maxi(1, roundi(a.position.distance_to(b.position)))`
   - `travel_ticks = maxi(1, ceili(float(distance) / float(distance_per_tick)))`
   - Casting before division prevents GDScript integer division from truncating remainders before `ceili`.

5. **Minor amounts of all resources in the home system**
   - Per product direction for Slice 2, the home system guarantees minor deposits of all four starting resources (`titanium_ore`, `volatiles`, `tungsten_ore`, `uranium_ore`) while strictly obeying each resource's allowed `planet_types`.
   - Existing deposits rolled in the home system are capped at `home_guaranteed_richness_max` (`2`), and guaranteed fallback deposits for rare resources (`abundance_weight <= 3`, i.e., `tungsten_ore` and `uranium_ore`) are placed at richness `1`. This enables initial early development across all branches while ensuring the player must expand outward for rich veins (3–5) and scale.
   - All existing `titanium_ore`/`volatiles` at distance 0 and `tungsten_ore`/`uranium_ore` within ≤ 3 jumps requirements are satisfied.

6. **Strict determinism and zero tick overhead**
   - Every random choice uses `WorldState.rng`; global RNG functions (`randi`, `randf`, `shuffle`, `pick_random`) are never used.
   - Resource IDs and edge candidates are sorted deterministically before consuming RNG or mutating state.
   - Generation runs once prior to play and adds no per-system loops to `SimulationEngine.step()`.

7. **Backwards-compatible data classes & no premature discovery flags**
   - New fields on `Lane` (`distance`), `Planet` (`planet_type`, `size`, `deposits`), and `WorldState` (`home_system_id`) use default trailing constructor arguments and are serialized in `to_dict()` (with sorted deposit keys).
   - No `explored` or `known` flags are added; discovery belongs to Slice 8.

## Decisions of 2026-12-29 (Slice 2b cleanup)

1. **Home system has small deposits of all four resources**
   - Decided by the project owner, 2026-12-29.
   - The home system guarantees small deposits of titanium ore, tungsten ore, uranium ore and volatiles. The existing cap of richness 2 remains.
   - Supersedes: the Slice 2 prompt rule that home has only titanium ore and volatiles, with tungsten and uranium within 3 jumps. Confirms Slice 2 decision 5 above.

2. **Rerouting a fleet mid-jump**
   - Decided by the project owner, 2026-12-29.
   - A fleet that receives a new order completes its current jump before following the new order.
   - Supersedes: nothing; this resolves a previously open question.

3. **Cleanup before Slice 3 and removal of an unused setting**
   - Decided by the project owner, 2026-12-29.
   - Complete Slice 2b cleanup before Slice 3. Remove the unused `home_resource_jump_limit` setting.
   - Supersedes: the use of `home_resource_jump_limit` introduced for the old Slice 2 home-start rule.

4. **Development workflow**
   - Decided by the project owner, 2026-12-29.
   - For now, Antigravity builds each slice from a specification, and the result is reviewed before the project owner merges.
   - `docs/ROADMAP.md` and `docs/decisions.md` are authoritative; other copies are summaries. Use a shared slice template, write acceptance tests before code, and end each slice with a learning walkthrough.
   - Supersedes: keeping the roadmap outside the repository.

5. **Godot version**
   - Recorded at the request of the project owner, 2026-12-29.
   - The project uses Godot `4.4.1.stable.official.49a5bc7b6`. Check the installed version before working and stop if it is missing or different.
   - Supersedes: nothing; it narrows the earlier general reference to Godot 4.4.

6. **Earlier hauling prototype**
   - Decided by the project owner, 2026-12-29.
   - Add Slice 6b, an automatic hauling prototype right after Slice 6 and before Slice 7.
   - Supersedes: first building automatic hauling in Slice 9.

7. **Fixed test ship classes**
   - Decided by the project owner, 2026-12-29.
   - Defer the component designer. Use a few fixed base classes named `TEST-<role>`, such as `TEST-hauler` and `TEST-scout`.
   - Supersedes: building the component designer in Slice 7 of the MVP.

8. **Player pressure and logistics controls**
   - Decided by the project owner, 2026-12-29.
   - Use uneven resources, building slots split into planetary and orbital slots, and upkeep. Depletion is undecided and deferred.
   - Players control logistics with both stock targets and priorities.
   - Supersedes: leaving the source of player pressure and the logistics controls undecided.

9. **Production chains and energy**
   - Decided by the project owner, 2026-12-29.
   - Use a recipe model that accepts multiple inputs, so additional resources can enter at any step alongside refining and combining. Specific recipes remain undecided.
   - Refining uses energy rather than fuel. Energy is produced by planetary reactors, power stations and similar buildings. Ships still burn fuel per jump.
   - Supersedes: any earlier assumption or proposal that refining consumes fuel.

## Decisions of 2026-12-29 (Slice 3 pathfinding)

1. **Lane density**
   - Decided by the project owner, 2026-12-29.
   - `extra_lane_chance` and its loader default are `0.05`.
   - Supersedes: `0.35` in Slice 2 decision 2, and resolves the open lane-density question.
2. **Route selection**
   - Decided by the project owner, 2026-12-29.
   - Routes use the lowest total `travel_ticks`, with a deterministic tie-break.
   - Implementation detail: break ties by fewer lanes, then by a fixed rule based on IDs.
   - Routing should leave a small place for fuel limits and fog-of-war restrictions later, without building them now.
   - Supersedes: single-hop-only movement.
3. **Movement events**
   - Decided by the project owner, 2026-12-29.
   - Log departure and final arrival. Intermediate systems emit a separate `FleetPassedThrough` event.
   - Supersedes: nothing.
4. **Rerouting**
   - Decided by the project owner, 2026-12-29.
   - A fleet given a new order mid-jump finishes its current jump, then follows the new route.
   - Supersedes: rejecting all orders while a fleet is in transit. Confirms Slice 2b decision 2.
