# Imperial Advent: MVP Roadmap

This roadmap and `docs/decisions.md` are the authoritative plans for the project. If `docs/decisions.md` records a newer decision that conflicts with this roadmap, the newer decision wins; flag the conflict and correct this roadmap. Items listed under Open questions are undecided.

## What the MVP is

A single-player, single-empire sandbox in a Godot window with text menus. The player starts in one home system, explores a generated galaxy, builds an economy with production chains on each planet, builds ships, and expands to new planets. There is no enemy and no combat in the MVP. Art and opponent AI can come later.

The MVP is done when a scripted bot can play from start to finish, reaching placeholder milestones such as exploring all 30 systems, holding 8 colonies and running every production chain, with no errors. Tune the milestones once the economy exists.

## Decided design

- Godot 4, GDScript, headless-testable simulation in `sim/`; the UI in `ui/` only reads state and sends commands.
- A fleet is the only movable unit and holds individual ships. Ships have names, hull and veterancy; damage is per ship.
- 1 tick = 1 game hour. Seeded RNG, fixed ticks. No replays or multiplayer.
- Views: planet management, solar system and galaxy. Text menus first; the same structure should support the later visual version.
- Travel is along fixed lanes. A fleet that receives a new order mid-jump completes its current jump before following the new order.
- Galaxy: 30 generated systems for the MVP, built so it can later grow to about 2,000. Systems start unexplored; discovery is added in Slice 8. Lane density is `extra_lane_chance` 0.05.
- Resources are distributed unevenly, and the home system has small deposits of all four starting resources, with richness capped at 2. Richer deposits outside the home system encourage expansion.
- Starting resources are recognizable real-world ones: titanium, tungsten and uranium, each as raw ore and refined metal, plus volatiles refined into fuel. Research later unlocks sci-fi materials and components.
- Production chains refine, join and combine resources. More base resources may be added later. Later stages can include chemical processes and advanced high-tech processes. Additional resources can enter at any step.
- Recipes are data and accept multiple inputs and outputs. Specific recipes are not yet decided.
- Refining uses energy rather than fuel. Energy comes from planetary reactors, power stations and similar buildings.
- Player pressure comes from uneven resources, building slots split into planetary and orbital slots, and upkeep.
- Resources sit in per-planet stockpiles. The player builds haulers, and the AI directs them. The player controls logistics with both stock targets and priorities.
- A hauler's cost depends on its components. Components can cost multiple resources, with titanium the most common. Tungsten is used, with titanium, for engines and heavy machinery. Until the component designer exists, use a few fixed test classes named `TEST-<role>`, such as `TEST-hauler` and `TEST-scout`.
- Ships burn fuel on every jump. They refuel at owned planets that hold fuel.
- No currency and no population for now.
- Every resource and component has an `unlocked_by` field, empty in the MVP, so research can use it later.

## MVP slices

Build in the order listed. Play after Slice 6b before committing to the details of later slices.

### Slice 1: Skeleton and fleet movement (done)

Headless Godot project, fixed-tick engine, commands, fleets of individual ships, and movement along one lane.

### Slice 2: Seeded galaxy generation (done)

- Seeded generator for systems, lanes and planets, with a connected lane graph.
- Each planet has a type, size and resource deposits, which the player cannot see until discovered.
- Generated systems carry no explored or known flags; discovery is added in Slice 8.
- Text dump of the galaxy.

Done when the same seed gives the same galaxy, every system is reachable, and a 2,000-system generation and 1,000 ticks run within a set time budget.

### Slice 2b: Cleanup before Slice 3 (done)

Add this roadmap and the current decisions to the repo, tighten the home-system test, remove the unused home-resource jump setting, and fix the README dump command.

Done when the changes in `docs/slices/02b-cleanup.md` are merged and checks pass.

### Slice 3: Pathfinding and multi-hop orders (done)

- Route with the lowest total `travel_ticks`, cached outside world state, with a deterministic tie-break. Log departure, final arrival, and separate pass-through events.
- `MoveFleet` takes a destination system and follows the route. A new order received mid-jump takes effect after the current jump ends.

Done when a fleet crosses several systems, a redirected fleet finishes its current jump before rerouting, and unreachable or invalid orders produce rejection events.

### Slice 4: Text UI shell (done)

- Godot `Control` scenes with text menus: galaxy, system and planet views, time controls (pause and speeds), an event log, and fleet orders.
- A debug toggle that reveals the whole galaxy until exploration exists.

Done when the player can run a fleet across the galaxy from the window, and a headless UI smoke test loads the main scene and runs a few frames.

### Slice 5: Stockpiles and extraction (done)

- Data-file definitions for resources and buildings: titanium, tungsten, uranium (ore and refined) and volatiles.
- Per-planet stockpiles and extraction buildings that produce from deposits.
- Resources are unevenly distributed, and buildings use planetary or orbital slots. Energy generation and daily upkeep use provisional MVP defaults pending project-owner review after Slice 8.

Done when a planet's stockpile grows as expected and the planet view shows it.

### Slice 6: Production chains and construction (done)

- Data-defined recipes with any number of inputs and outputs, for refining, joining and combining resources. Refining consumes energy.
- A construction queue for buildings, paid from the local stockpile, respecting planetary and orbital slots.
- Add any energy generation and upkeep not already added in Slice 5.

Done when a planet builds a building, runs a two-step chain, and stalls cleanly when an input or energy is missing.

### Slice 6b: Automatic hauling prototype (done — headless verified; manual playtest queued post-Slice-8)

- A rough prototype with two pre-owned planets and a few pre-placed `TEST-hauler` ships.
- Show why each hauler took or skipped a job.
- Playtest before proceeding to Slice 7.

Done when the haulers move goods automatically between the two planets and the results have been played and reviewed.

### Slice 7: Fixed ship classes (done)

- A few fixed test classes named `TEST-<role>` (`TEST-hauler`, `TEST-scout`, and so on), replacing the component designer for now.
- Cover the four roles needed in the MVP: scout, hauler, outpost ship and colony ship. Each has a resource cost, cargo capacity where needed, fuel capacity and fuel burn.
- The interactive component and design screen is deferred.

Done when the player can see the cost and range of each test class.

### Slice 7b: Shipyards and refuelling (done)

- A shipyard builds ships, paying from the planet's stockpile. New ships get names and join a fleet.
- Ships carry fuel. `MoveFleet` checks the route's fuel cost against the fleet's weakest ship and rejects orders it cannot finish.
- Owned planets with fuel refuel ships there.

Done when the player can build each ship type, fly a scout until its fuel runs low, and refuel it at home.

### Slice 8: Exploration and fog of war (done)

- An empire knowledge record in the sim: systems are unknown, known, explored or surveyed, and deposits are revealed by discovery.
- Scout and survey orders. The UI shows only what the empire knows.
- Scouts are limited by fuel range. Start with the home system and its neighbors known, and one free scout.

Done when a new game shows only what the player knows, and survey results appear in the planet view.

### Slice 9: Autonomous logistics, first version (done)

- Planets post requests below a target level and offers above a keep level, fuel included.
- A logistics system matches them and assigns player-built haulers through commands, using stock targets and priorities.
- Haulers are fuel-aware, have cargo capacity, load and unload, and can be switched between automatic and manual control.

Done when a starved planet gets supplies from a surplus planet with no manual hauler orders.

### Slice 10: Expansion (done)

- Outposts and colonies, ownership, and a new colony's own stockpile and buildings.
- Colony ships carry starter supplies. Owned planets with fuel become refuelling points.
- Terran planet type and a guaranteed Terran homeworld with generous starting power headroom.
- Two-tier discovery: a flyby reveals planet count and types; a scout survey reveals size, slots, and deposits.
- Building pause and demolish, and a short grace window when switching recipes.

Done when the player can colonize a surveyed planet and it joins the logistics network.

### Slice 11: Logistics at scale and the status board (done)

- Add distance limits to the stock targets and priorities, and detect stuck or idle haulers.
- A text board showing shortages, requests, assignments and why a planet is starved.
- Two-axis upgradable shipyards and fleet auto-reinforcement, completed before Slice 12 so their data is part of the saving system.

Done when a 2,000-system galaxy with many haulers stays within the time budget and every shortage can be explained on the board. Whether to defer the scale test is an open question.

### Slice 12: Save and load (done)

Full save and load built on `to_dict()`.

Done when a loaded game continues exactly as the unsaved one would.

### Slice 13: Basic UI (done)

- Interactive 2D star map with pan, zoom, and clicking to select systems; ship and fleet icons; live route lines.
- Economy and stockpile sparkline charts.
- Menus and panels built on the existing text views.

Done when the player can manage the empire through the graphical map and panels. Review and playtest after this slice.

### Slice 14: Autonomous playthrough and balance gate

- A scripted bot plays through the milestones headlessly.
- Tune costs, rates and travel times.

Done when the bot reaches every milestone and the game feels playable by hand.

A system power relay, which needs a technology or research hook, is deferred until after Slice 14.

## After the MVP

Combat and veterancy, opponent AI, currency and prices, population, research, advanced chemical and high-tech production chains, art, and 2,000 systems in play. The component designer is deferred, and its timing is not yet decided.

## Rules for every slice

- Read `docs/decisions.md` and this roadmap first. Flag any conflict with the slice prompt and wait for the project owner.
- Install nothing without asking the project owner.
- Commands only. Anything that changes state, including automatic hauler orders, goes through the command queue.
- Knowledge lives in the sim. The UI shows only what the sim says the player knows.
- Work scales with activity. No per-tick loops over every system.
- Plan first. The agent lists files and structures and waits for the project owner's OK.
- Write acceptance tests before the code.
- One slice per session and per git branch. The project owner merges.
- Every slice ends with a passing `tests/check.sh`, a plain-English walkthrough, one small change for the project owner to make, and an entry in the decision log.
- Every slice file uses the same headings: 1. Task and context; 2. Before writing code; 3. Objective; 4. Rules that apply; 5. Scope and data; 6. Deliverables; 7. Verification; 8. Out of scope; 9. Learning walkthrough.

## Open questions

- **Energy:** Slice 5 uses local, instantaneous, unstored energy from solar arrays and uranium-consuming fission reactors as a provisional MVP default. Pending project-owner review after Slice 8; energy sharing and storage remain undecided.
- **Upkeep:** Slice 5 charges fission reactors 1 uranium per 24 ticks as a provisional MVP default. Pending project-owner review after Slice 8.
- **Orbital slots:** Slice 5 defines provisional planetary and orbital buildings and slot counts. Pending project-owner review after Slice 8.
- **Recipes:** Slice 6 adds five provisional recipes and hull parts as a design spec MVP default. Pending project-owner review after Slice 8; final recipes and quantities remain undecided.
- **Automatic hauling:** Slice 6b uses provisional hauling, reservation, and prototype defaults. Pending project-owner review and manual playtesting after Slice 8.
- **Fixed ship classes:** Slice 7 defines four provisional test ship classes and their costs, cargo, and fuel statistics. Pending project-owner review after Slice 8.
- **Shipyards and refuelling:** Slice 7b uses a provisional Orbital Shipyard, starter fuel, and refuelling rate. Pending project-owner review after Slice 8.
- **Depletion:** deferred. Undecided whether deposits run out or decline.
- **Armour:** whether to leave armour out until combat exists or give it another use.
- **Logistics scale test:** whether to move the 2,000-system logistics test out of Slice 11 to after the MVP.
- **Fleet splitting and merging:** whether to add splitting and merging fleets.
- **Exploration:** Slice 8 uses provisional survey duration, starting knowledge, and fog-of-war display defaults. Pending project-owner review after Slice 8.
- **Fuel tuning:** fuel burn amounts, tank sizes and refuelling speed.
