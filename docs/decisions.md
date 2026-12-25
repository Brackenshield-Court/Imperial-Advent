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
