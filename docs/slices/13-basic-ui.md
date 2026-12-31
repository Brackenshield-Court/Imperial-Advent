# Slice 13 Design Spec: Basic Graphical UI

**Target Repo:** public repository (no personal names or project metadata)
**Baseline:** `main` after Slice 12 (Save/Load)

## 1. Objective
Take the game out of text-only views. The game still uses light visuals, but it gets working menus, a drawn star map, and charts. **Done when** a player can play a full session (explore, survey, colonize, build, set logistics, manage fleets, save/load) almost entirely by clicking, without reading raw text dumps, and every graphical view respects fog of war exactly as the text views do.

Hard rules (unchanged):
- The UI only reads sim state and sends `Command`s. No sim logic in `ui/`.
- Fog of war: graphical views use the same visibility helpers (`get_visible_system_ids`, `_can_view_system_planets`, `_can_view_planet`, `is_planet_deposits_visible`). Add a test for each new view.
- No new binaries, addons, fonts or asset packs. Use Godot built-ins only: `Control`, `_draw()`, `Theme`, `StyleBoxFlat`, `Line2D` and `Polygon2D` where helpful. Placeholder shapes and colors only.
- `Debug: Reveal Galaxy` stays defaulted `true` for testing and is clearly documented as a must-turn-off-before-launch setting.

## 2. Scope (priority order: ship 2.1 to 2.4 first, then 2.5 and 2.6 if time allows)

### 2.1 Graphical Galaxy Map (`ui/views/galaxy_map_view.gd`, replaces the galaxy text list as the default view)
- A custom `Control` that uses `_draw()` to render systems at their `StarSystem.position`, scaled to fit. Draw lanes as lines.
- Visual states: **unknown** is not drawn. **Known** is a dim hollow circle with lanes only to other known systems. **Explored** is a filled circle. **Surveyed** is a filled circle with a ring. The **home** system gets a crown or diamond marker. **Owned** systems get a colored badge (green for colony, teal for outpost).
- Fleets: small triangles at their system. In-transit fleets are drawn interpolated along the lane by `(tick - depart_tick) / travel_ticks`. If the depart tick isn't stored, place them at the lane midpoint; don't add sim state just for this. Auto-haulers, scouts and other fleets get distinct colors.
- Selected fleet's planned route: a highlighted polyline through `remaining_route`.
- Controls: mouse-wheel zoom (clamped), right- or middle-drag pan, left-click a system to select it and show a hover tooltip with its name and knowledge level, double-click to open `SystemView`. With a fleet selected, right-click a system to issue `MoveFleet`, which shows the same fuel preview and guard as `FleetPanel`.
- Keep the text galaxy list reachable as a "List" toggle for accessibility and tests.
- Performance: draw only systems inside the viewport rect. 2,000 systems must redraw under 16 ms at default zoom (headless timing test on the draw-list build step).

### 2.2 System View Orbit Diagram (upgrade `system_view.gd`)
- The star sits at center and planets on concentric orbit rings by `orbit_index`. Planets are colored by type (terran green-blue, rocky tan, icy pale blue, gas giant orange, asteroid belt as a dotted ring), sized by `size` only when surveyed and uniform before that.
- Badges show colony, outpost and shipyard. Click a planet to open `PlanetView`.
- Fleets present are listed as clickable chips.

### 2.3 Planet View Panels (restyle `planet_view.gd`, no logic changes)
- Header card: name, type, settlement tier, and an energy bar (`energy_consumed / energy_produced`, red on brownout).
- Slot grid: planetary and orbital slots as tiles. A filled tile shows the building name, a status color (active green, stalled amber, paused grey) and Pause and Demolish buttons. An empty tile has a **Build ▸** menu button listing buildings allowed on that slot type and planet type, with cost and an affordability tint.
- Stockpile table with aligned columns: Resource, Stock, Target, Keep, Max Jumps, Priority. Show a small inline delta arrow (up, down or flat) comparing to the stockpile 24 ticks ago (see 2.5).
- Shipyard card: slipways, scale tier (with "(paused)"), queue as progress bars, and a **Queue Ship ▸** menu.

### 2.4 Menus, Theme and Navigation
- Top `MenuBar` (or `HBoxContainer` of `MenuButton`s): **Game** (New Game with a seed field, Save, Load ▸ list, Quit), **View** (Galaxy, System, Planet, Ship Classes, Logistics, Charts), **Debug** (Reveal Galaxy toggle).
- Keyboard shortcuts: Space pauses, 1/2/3 set speed, G galaxy, L logistics, C charts, F5 quick-save, F9 quick-load, Esc goes back.
- After any load (F9, Game ▸ Load, or New Game), the UI returns to the galaxy map centred on the home system, with the selection cleared, the breadcrumb reset, and the `HistoryRecorder` emptied. No view state is restored. The UI smoke test asserts this.
- One `Theme` resource built in code (`ui/theme/game_theme.gd`) with a dark sci-fi palette, consistent font sizes, `StyleBoxFlat` panels with 4 px radius, and a defined accent color. Apply it at the root.
- Breadcrumb bar: Galaxy ▸ System ▸ Planet, each part clickable.
- A toast / notification strip for important events (ship completed, colony founded, hauler stuck, reinforcement stranded, fleet over template, order rejected). Click a toast to jump to its subject. Respect fog.

### 2.5 Charts (`ui/views/charts_view.gd`), required in a minimal form
- New sim-free UI-side `HistoryRecorder` (`ui/history_recorder.gd`). Every 6 ticks it samples, from visible owned planets only: total stockpile per resource across the empire, total energy produced and consumed, the number of colonies, outposts, fleets and auto-haulers, and open shortages from `build_status_board`. Use a ring buffer of 200 samples. It is UI state, not saved. If you want history to survive save/load, rebuild empty on load and note that in `docs/decisions.md`.
- Line charts drawn with `_draw()`: (a) stockpile per resource over time, with a toggleable legend; (b) energy produced versus consumed; (c) colonies and fleets count. Each chart gets axes, min/max labels and a hover readout of the value at the cursor.
- Per-planet mini sparkline in `PlanetView` for each stockpiled resource, using the same recorder filtered by planet.

### 2.6 Logistics Board and Fleet Panel polish (if time allows)
- Logistics board as a sortable table. Color shortage rows by starvation reason, and make planet and fleet names clickable to navigate.
- Fleet panel: ship list with hull and fuel bars, cargo bar, auto-haul and auto-reinforce toggles as switches, template counts as spin boxes.

## 3. Out of scope
Real art and sprites (the Prodigal concepts come post-MVP), sound, animations beyond fleet interpolation, settings menu persistence, localization, and a mobile layout.

## 4. Verification
1. Headless UI smoke tests for each new view: instantiate it against `create_default_game(seed)` and assert node creation, no `SCRIPT ERROR`, and that each draw-list builder returns the expected counts.
2. **Fog tests (blocking):** with Reveal Galaxy **off**, the galaxy map's draw list contains only known or higher systems, lanes only between known systems, no unknown-system fleet markers, and planet sizes or deposits only for surveyed systems. Toasts and tooltips don't leak unknown names.
3. Interaction tests: simulated click on a system selects it, double-click opens `SystemView`, and right-click with a fleet selected enqueues exactly one `MoveFleet` (or shows the fuel guard and enqueues none). The Build menu enqueues `QueueBuilding`, Pause and Demolish enqueue their commands, and F5/F9 round-trip through `SaveSystem`.
4. Charts: after 120 ticks, the recorder holds 20 samples and chart point counts match. The energy chart reflects a brownout.
5. Performance: draw-list build for 2,000 systems under 16 ms at default zoom, and under 50 ms fully zoomed out.
6. All existing tests stay green (keep the text views reachable). `tests/check.sh` exit 0, 0 `SCRIPT ERROR`s, gitleaks and identifier sweep clean.
7. A screenshot isn't available headless, so the PR body must list every view and control added with a one-line description of how to reach it.
