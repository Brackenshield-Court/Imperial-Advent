# Slice 2b: Cleanup Before Slice 3 (Imperial Advent)

## 1. Task and context

Work in this repository. Read `docs/decisions.md` first, then `AGENTS.md` and `docs/ROADMAP.md` if it exists. Flag any conflict between those files and this prompt.

Start from an up-to-date `main` with a clean working tree, and use a new branch, `slice-02b-cleanup`. If the working tree has unrelated changes, or if that branch already exists, tell me before proceeding. Commit only to this branch. Do not commit to or push to `main`, and do not merge. I will review and merge the work myself. Ask me before pushing the branch or opening a pull request.

Slices 1 and 2 are done: a fixed-tick simulation with fleets, and seeded galaxy generation. This slice records the current plan and decisions and cleans up leftovers from Slice 2. This repository is public, so do not add personal information or anything unrelated to the project.

**Environment:** Use Godot 4.4.1. Run `godot --version`; the expected output is `4.4.1.stable.official.49a5bc7b6`. If Godot is missing or the version differs, stop and tell me. Install or download nothing, including Godot, packages and tools, without asking me first.

## 2. Before writing code

List the files you will create or change, state any conflicts or assumptions, and wait for my OK. You may run the existing checks to record a baseline before planning. Do not edit files or create the branch until I approve the plan.

Known difference, already resolved by this prompt: `docs/slices/02-galaxy-generation.md` and the current `tests/test_galaxy_generation.gd` describe the older home-start rule, while decision 5 in `docs/decisions.md` records all four resources at home. The all-four rule is correct.

## 3. Objective

Bring the repository's documentation, tests and settings into line with the decisions of 2026-12-29, without changing the generated galaxies or adding game mechanics.

## 4. Rules that apply

- Everything in `AGENTS.md` and the current `docs/decisions.md`.
- Keep old decision entries and `docs/slices/02-galaxy-generation.md` unchanged as history. New decisions supersede older ones by reference.
- The same seed must generate exactly the same galaxy as before. Do not change RNG use.
- Do not edit tests to make them pass. **One exception:** I explicitly authorize the change to `tests/test_galaxy_generation.gd` described in section 5, item 3, to enforce the current home-system rule. This does not authorize any other test change or any weakening of that test. If another test looks wrong, stop and tell me.
- Leave `extra_lane_chance` at `0.35` in `content/galaxy.json` and leave the loader default unchanged. I have not decided whether to change lane density.
- Do not present an open question or an undecided proposal as a decision.

## 5. Scope and data

### 1. Create `docs/ROADMAP.md`

Create the file with exactly the contents of the block below, excluding the surrounding fence.

~~~~markdown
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
- Galaxy: 30 generated systems for the MVP, built so it can later grow to about 2,000. Systems start unexplored; discovery is added in Slice 8. Lane density stays at `extra_lane_chance` 0.35 until the project owner decides otherwise.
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

### Slice 2b: Cleanup before Slice 3

Add this roadmap and the current decisions to the repo, tighten the home-system test, remove the unused home-resource jump setting, and fix the README dump command.

Done when the changes in `docs/slices/02b-cleanup.md` are merged and checks pass.

### Slice 3: Pathfinding and multi-hop orders

- Shortest route across lanes, cached.
- `MoveFleet` takes a destination system and follows the route. A new order received mid-jump takes effect after the current jump ends.

Done when a fleet crosses several systems, a redirected fleet finishes its current jump before rerouting, and unreachable or invalid orders produce rejection events.

### Slice 4: Text UI shell

- Godot `Control` scenes with text menus: galaxy, system and planet views, time controls (pause and speeds), an event log, and fleet orders.
- A debug toggle that reveals the whole galaxy until exploration exists.

Done when the player can run a fleet across the galaxy from the window, and a headless UI smoke test loads the main scene and runs a few frames.

### Slice 5: Stockpiles and extraction

- Data-file definitions for resources and buildings: titanium, tungsten, uranium (ore and refined) and volatiles.
- Per-planet stockpiles and extraction buildings that produce from deposits.
- Resources are unevenly distributed, and buildings use planetary or orbital slots. Add energy generation and upkeep here or in Slice 6, once the project owner settles how they work.

Done when a planet's stockpile grows as expected and the planet view shows it.

### Slice 6: Production chains and construction

- Data-defined recipes with any number of inputs and outputs, for refining, joining and combining resources. Refining consumes energy.
- A construction queue for buildings, paid from the local stockpile, respecting planetary and orbital slots.
- Add any energy generation and upkeep not already added in Slice 5.

Done when a planet builds a building, runs a two-step chain, and stalls cleanly when an input or energy is missing.

### Slice 6b: Automatic hauling prototype

- A rough prototype with two pre-owned planets and a few pre-placed `TEST-hauler` ships.
- Show why each hauler took or skipped a job.
- Playtest before proceeding to Slice 7.

Done when the haulers move goods automatically between the two planets and the results have been played and reviewed.

### Slice 7: Fixed ship classes

- A few fixed test classes named `TEST-<role>` (`TEST-hauler`, `TEST-scout`, and so on), replacing the component designer for now.
- Cover the four roles needed in the MVP: scout, hauler, outpost ship and colony ship. Each has a resource cost, cargo capacity where needed, fuel capacity and fuel burn.
- The interactive component and design screen is deferred.

Done when the player can see the cost and range of each test class.

### Slice 7b: Shipyards and refuelling

- A shipyard builds ships, paying from the planet's stockpile. New ships get names and join a fleet.
- Ships carry fuel. `MoveFleet` checks the route's fuel cost against the fleet's weakest ship and rejects orders it cannot finish.
- Owned planets with fuel refuel ships there.

Done when the player can build each ship type, fly a scout until its fuel runs low, and refuel it at home.

### Slice 8: Exploration and fog of war

- An empire knowledge record in the sim: systems are unknown, known, explored or surveyed, and deposits are revealed by discovery.
- Scout and survey orders. The UI shows only what the empire knows.
- Scouts are limited by fuel range. Start with the home system and its neighbors known, and one free scout.

Done when a new game shows only what the player knows, and survey results appear in the planet view.

### Slice 9: Autonomous logistics, first version

- Planets post requests below a target level and offers above a keep level, fuel included.
- A logistics system matches them and assigns player-built haulers through commands, using stock targets and priorities.
- Haulers are fuel-aware, have cargo capacity, load and unload, and can be switched between automatic and manual control.

Done when a starved planet gets supplies from a surplus planet with no manual hauler orders.

### Slice 10: Expansion

- Outposts and colonies, ownership, and a new colony's own stockpile and buildings.
- Colony ships carry starter supplies. Owned planets with fuel become refuelling points.

Done when the player can colonize a surveyed planet and it joins the logistics network.

### Slice 11: Logistics at scale and the status board

- Add distance limits to the stock targets and priorities, and detect stuck or idle haulers.
- A text board showing shortages, requests, assignments and why a planet is starved.

Done when a 2,000-system galaxy with many haulers stays within the time budget and every shortage can be explained on the board. Whether to defer the scale test is an open question.

### Slice 12: Save and load

Full save and load built on `to_dict()`.

Done when a loaded game continues exactly as the unsaved one would.

### Slice 13: Balance and the playthrough gate

- A scripted bot plays through the milestones headlessly.
- Tune costs, rates and travel times.

Done when the bot reaches every milestone and the game feels playable by hand.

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

- **Energy:** how energy is generated, shared, stored and consumed, and what reactors or power stations consume. Needed for Slices 5–6.
- **Upkeep:** what upkeep consumes and what incurs it.
- **Orbital slots:** which buildings use orbital slots and which use planetary slots.
- **Recipes:** the specific recipes and quantities.
- **Depletion:** deferred. Undecided whether deposits run out or decline.
- **Lane density:** whether to lower `extra_lane_chance`; changing it from 0.35 to 0.05 has been proposed. Keep 0.35 until decided.
- **Armour:** whether to leave armour out until combat exists or give it another use.
- **Logistics scale test:** whether to move the 2,000-system logistics test out of Slice 11 to after the MVP.
- **Fleet splitting and merging:** whether to add splitting and merging fleets.
- **Fuel tuning:** fuel burn amounts, tank sizes and refuelling speed.
~~~~

### 2. Append decisions to `docs/decisions.md`

Append the following block to the end of the file, excluding the surrounding fence. Keep every existing entry unchanged and keep the history intact. Later entries take precedence over the entries they supersede.

~~~~markdown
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
~~~~

### 3. Tighten the home-system test

This is the single authorized test change. Update `tests/test_galaxy_generation.gd` in place. After my approval, make this test change before removing the unused setting.

- Keep generating 30-system galaxies for seeds 1 through 100.
- For every seed, the home system itself must contain all four starting resources: `titanium_ore`, `tungsten_ore`, `uranium_ore` and `volatiles`. A deposit in a neighboring system does not count.
- For every seed, every deposit on every planet in the home system must have richness of at most 2. Check each home deposit, not just one per resource.
- Use a fixed limit of 2 in the test, and name the seed and resource in failure messages.
- Keep the existing general check that deposit richness is between 1 and 5, and keep all other existing checks: connectivity, lanes, planet types, determinism and relative abundance. Deposits outside the home system may still have richness up to 5.
- Remove the old test constant and conditions for the three-jump rule.
- Continue to read only `to_dict()` output.

Show that the updated test detects three separate temporary breakages: a missing tungsten or uranium deposit at home while that resource still exists nearby; a missing titanium or volatiles deposit at home; and a home deposit with richness above 2. Make one temporary change at a time, run the galaxy test, show the failure, and revert it. The failure must be an assertion failure from the home-system checks, not a script or parse error. Revert every temporary change; none may be committed.

### 4. Remove `home_resource_jump_limit`

- Remove `home_resource_jump_limit` from `content/galaxy.json`.
- Remove it from the required keys and the returned configuration in `sim/core/content_loader.gd`.
- In `sim/generation/galaxy_generator.gd`, remove the `jump_limit` variable, the corresponding argument, and the unused `_jump_limit` parameter of `_ensure_home_resources()`. Keep the remaining positional arguments in the correct order.
- Search the whole repository for the setting and its aliases, and remove any other current references.
- Historical text may remain only in existing entries of `docs/decisions.md`, in the new decision that records the removal, in `docs/slices/02-galaxy-generation.md`, and in the saved copy of this prompt.

### 5. Fix the README dump command

In `README.md`, replace the galaxy dump command with the following, run from the repository root:

```bash
godot --headless --path . --import
godot --headless --path . --script res://tools/dump_galaxy.gd -- --seed=42
```

Explain in one sentence that a fresh clone needs the import step before the dump command works.

### 6. Add rules to `AGENTS.md`

Append this numbered section after the existing rules, keeping the existing rules:

~~~~markdown
7. **Decisions, Installation & Test Order**
   - Read `docs/decisions.md` and `docs/ROADMAP.md` before starting any slice. Flag conflicts with the current task to the project owner and wait for an answer.
   - Install or download nothing without asking the project owner.
   - Write acceptance tests before writing the code they test.
~~~~

### 7. Save this prompt

Save this entire prompt as `docs/slices/02b-cleanup.md`.

## 6. Deliverables

- `docs/ROADMAP.md`
- The appended decisions in `docs/decisions.md`
- The tightened `tests/test_galaxy_generation.gd`
- Removal of the unused setting from content, loader and generator
- The corrected `README.md`
- The updated `AGENTS.md`
- `docs/slices/02b-cleanup.md`
- A report with the branch name, changed files, verification results and learning walkthrough

## 7. Verification

- `./tests/check.sh` exits 0 and ends with `All checks passed.`, with no `SCRIPT ERROR`. `tests/check.sh` also runs `tests/run_tests.sh`, which requires each test suite to exit 0 and end with `PASS`.
- Show the failure output for each of the three temporary breakages, then confirm that all temporary changes were reverted and the checks pass again.
- Search tracked files for `home_resource_jump_limit`, `jump_limit` and `HOME_JUMPS`; only the historical documentation listed above may mention them. Confirm that `extra_lane_chance` is still `0.35`.
- Compare galaxy dumps before and after the cleanup for seeds 42 and 7; the output must be identical.
- Run the corrected README commands on a fresh clone, or on a copy of the project without a `.godot` folder, to show that they work on a fresh project. Show a short excerpt.
- Check that existing decision entries are unchanged and that the new roadmap and decision entries match this prompt.
- Show the final diff summary and confirm that no temporary changes or generated import files are included.

## 8. Out of scope

Slice 3 pathfinding and multi-hop movement, UI, stockpiles, extraction, production, energy, upkeep, building slots, logistics, and any other new mechanic. Do not change lane density, resource placement or any other game balance.

## 9. Learning walkthrough

Explain briefly in plain English how the loader and generator used the removed setting, and why the new test catches problems that the old one missed.

Then give me one small change to make myself: run the two README commands with seed 123 and check by eye that the home system has all four resources at richness 2 or lower. Review what I find.
