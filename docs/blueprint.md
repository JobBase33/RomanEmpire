# Roman Tycoon Blueprint

Source of truth for the build. Structure below is locked. Balance numbers (costs, timers, output) are expected to change after playtesting, so keep them in data files, never in code.

Platform: Godot 4, Android first, iOS later. Orientation: not decided yet (recommendation: portrait). Ask before UI work.

## 1. Game design

A tap-to-collect idle tycoon with a cartoon isometric look. Buildings produce on their own, the player taps each one to collect, spends coins plus a material on upgrades, and reaches city center level 10 to unlock the next city. Players should reach Rome in about a week of casual play.

- Collecting: tap each building to collect. Output is stored up to a storage cap that grows with level.
- Upgrade timers: real time, never more than 12 hours. Players start with 2 simultaneous upgrades (builders) and unlock more later.
- Employees: bought, not assigned. Each building has 5 hire slots, unlocking at levels 2, 4, 6, 8 and 10 (starting guess, tune in data). Each hire adds output.
- Levels: every building maxes at level 10. Its look changes at levels 1, 4, 7 and 10.
- Resources: coins, food, wood, stone, iron, tools. The forge turns iron into tools. Every upgrade costs coins plus one material.
- Level cost growth: about 1.5x per level, with a few hand-tuned exceptions. The growth value lives in the data files.
- Villagers: they never eat. They walk around as pure decoration, capped at a few dozen on screen. Hires and housing raise the cap.
- Unlock order: farm, lumber camp, quarry, iron mine, then the city buildings.
- City center gating: each city center level requires certain other buildings at a minimum level (for example, center level 5 needs the farm and forge at level 5). Gating rules live in data.
- No free building placement. Plots are fixed per city.

## 2. Buildings in each city

| Building | Count per city | What it does |
| --- | --- | --- |
| City center | 1 | Gate. Level 10 unlocks the next city |
| Farm | 1 | Food |
| Lumber camp | 1 | Wood |
| Quarry | 1 | Stone |
| Iron mine | 1 | Raw iron |
| Forge group | up to 6 buildings | Turns iron into tools |
| Market group | up to 6 buildings | Coins |
| Barracks group | up to 6 buildings | Strength stat, reserved for Colosseum fights later |
| Housing group | up to 6 bundles | Raises villager cap and unlocks extra hire slots nearby |
| Roads | whole district | Small output boost to every building, levels 1 to 10 |
| Colosseum plot | 1 | Reserved, locked until a future update |

A group has one tap, one storage pool and one "last collected" timestamp. Each building inside a group has its own level and its own upgrades. The group's output is the sum of its buildings.

## 3. Cities

- First release: starting village, Capua, Ostia, Rome.
- Later updates: Gaul, Carthage, Egypt, Britannia, and other civilizations.
- Every city uses the same building types, laid out differently and drawn in its own style. A unique extra building per city (an Ostia harbor, for example) is optional.
- Old cities keep producing after the player moves on.
- A "collect all in this city" button unlocks as a mid-game reward (suggested: city center level 5).
- City switching: tabs at launch. A world map comes later.

## 4. Data, saves, screens

Data files: building types, resources, hire costs and city center gating rules each have their own file. Each city has a layout file listing its buildings, positions and art set. Nothing Roman is hardcoded, so a new civilization is new data and new art, not new code.

Balance: all costs, timers and output live in data files that can be exported from a Google Sheet. No separate offline cap, because storage caps already limit how much builds up.

Production math: never loop over buildings every frame. Compute waiting output from the last-collected timestamp when needed. Tick at most once per second. Update the UI through signals only when a value changes. Pool objects for floating text and villagers.

Save file (one JSON file):
- Version number so updates never break old saves
- Current resources and builder count
- Per city: unlocked or not, and every building's level, hires and last-collected timestamp
- The upgrade queue with finish times
- Strength stat (reserved for the Colosseum)
- Purchase flags
- Autosave every 30 seconds and whenever the app goes to the background. Villagers are not saved, they are rebuilt from hires and housing.
- Timers use the phone's clock. The game refuses to let time go backward.

Cloud save at launch through Google Play Games and Apple's equivalent. On conflict, the save with more progress wins, with a prompt for close calls. The stores restore purchases after reinstall.

Screens:
- City view: isometric city with pan and zoom. A badge on a building means it is full or an upgrade finished.
- Top bar: the six resources and a builder counter.
- Building popup: tapping collects first, then a bottom sheet shows level, output, storage, hires and the upgrade button with cost and time.
- City center popup: the same, plus the list of buildings needed for the next level.
- City tabs, shop, settings. The shop sells extra builders, remove ads and starter packs.
- Notifications when an upgrade finishes or a building is full, with an off switch.
- Rewarded ad: optional, cuts about 30 minutes off an upgrade.

## 5. Art contract

Images load from res://art/<city>/<buildingId>_L<NN>.png where NN is 01, 04, 07 or 10.
- Levels 1-3 use L01, levels 4-6 use L04, levels 7-9 use L07, level 10 uses L10.
- If a file is missing, draw a colored box with the building name so the game still runs.
- Real art is made separately in Canva and dropped into the art folder.
- Art style: cartoon isometric, thick dark outlines, saturated colors, three-quarter view from above-left, no ground tile on buildings, plain background removed before import. Buildings differ in size, so fit each to a size grid.
- Text such as names and banners is drawn in the game, never in the images.

Approximate art count: about 160 building images (10 building types x 4 milestone looks x 4 cities), plus ground scenery per city, 4 to 6 villager types, 6 resource icons and about 30 interface pieces.

## 6. Later list (do not build yet)

Colosseum fights, the four later provinces and other civilizations, daily quests, a world map, more builders, extra monetization.

## 7. Additions (locked; all numbers stay in data files)

1. Village coins: the starting village has a market group that starts with one stall. The city center is a pure gate and produces nothing. The player also starts with a small pile of coins, food and wood, enough for the first two or three upgrades.
2. What unlocks each building type is the city center level: level 1 starts the farm and market, 2 the lumber camp, 3 the quarry, 4 the iron mine, 5 the forge and the "collect all" button, 6 housing, 7 barracks. Gating rules also still require specific buildings at minimum levels, as in the blueprint.
3. Buildings inside a group unlock one at a time. The next building in a group opens when the previous one reaches level 3.
4. The market needs no inputs. It produces coins on its own. Ignore any earlier wording that says it turns goods into coins.
5. The forge is the only processing building. When tapped, it converts the stored iron into tools.
6. A new game starts with: city center level 1, one farm, one market, and the starting resource pile from item 1.
7. Orientation: portrait.
8. Buying buildings: new buildings are bought from a Build menu, not by tapping plots. Empty plots are never shown. Positions are still fixed per city in the layout file; a bought building appears at its spot (this refines "No free building placement" in section 1, it does not replace it).
9. Direction: the city should end up full of buildings and feel lively. Keep this in mind for layouts (dense, few gaps), villagers and decoration in later phases.
10. Decisions made while building the rest (the blueprint left these open; all numbers are in data files and can change):
    - Forge: it builds up work over time like any building. A tap turns iron from the player's stock into tools, one iron per tool, up to the work waiting. With no iron, nothing is lost; the work keeps waiting.
    - Roads: one per city, with no spot on the map. Bought and upgraded in the Build menu, opens at city center level 3, +3% output per level for every building in that city. Streets are drawn between the building blocks and widen with the level.
    - Housing: each level adds villagers. Every 8 housing levels in a city open one extra worker slot in every building of that city, up to 3 extra. "Nearby" is read as "in the same city".
    - Barracks: each gives strength, growing with level. Strength is only a number until the Colosseum exists.
    - Cities: every city has all building types. Group sizes grow: village 3 markets, 3 housing, 2 forges, 2 barracks; Capua 4/4/3/3; Ostia 5/5/4/4; Rome 6/6/6/6. A new city starts with a center, a farm and a market.
    - Economy: all cities share one stock of resources. Each city file has an "economy" scale for cost, output and timer length, so later cities cost more and produce more.
    - Gating: one "default" rule set for every city in gating.json; a city can have its own set under its id.
    - Colosseum plot: reserved in each city's layout file, not shown in the game.
    - Villagers: a few at the start, up to 40 on screen in a finished city, walking between buildings.
    - Pacing, measured with a simulated casual player (eight short visits a day): Capua opens on day 3, Ostia on day 6, Rome on day 8, Rome is finished on day 12.
11. Not built, because they need store or SDK accounts or are on the later list: ads, purchases and the shop, extra builders, cloud save, phone notifications, the Colosseum, later provinces, daily quests, the world map.
12. Target look: a dense cartoon isometric city (reference image supplied by the owner): tiled roofs and columns, paved streets, city walls with towers, a river with a bridge, an aqueduct, cypress trees, statues, braziers, banners, tents, citizens and soldiers. Until real art exists the game draws stand-ins in that style. Each city's layout file places the wall, river, aqueduct and decorations, and gives the city center level at which each appears, so the city fills in as it grows.
13. Inside and outside the wall: only city buildings (city center, markets, forges, housing, barracks) stand inside the city. The farm, lumber camp, quarry and iron mine stand outside the wall, the farm and lumber camp by one gate and the quarry and mine by the opposite one, each pair on a track leading into the city.
14. Watchtowers: a group of defensive towers standing just inside the wall (4 in the village, 5 in Capua, 6 in Ostia, 8 in Rome). Bought in the Build menu from city center level 4, upgraded like any building, and not required for any city center level. They start as wooden lookouts, turn to stone at level 7 and carry a ballista at level 10. Each gives defense, a number reserved for invaders in a future update, the same way barracks give strength for the Colosseum. Invaders themselves are not built.
15. City grid: every city is laid out on one isometric tile grid. Buildings have footprints in tiles and stand on them; roads are whole tiles in straight lines; blocks between roads are exactly as large as the buildings they hold, with leftover tiles given to decorations; scenery stands only on free tiles; draw order follows col + row. Footprints and per-sprite scale and offset live in the building data, and a debug overlay (G) shows the grid and reports overlaps. Details are in the README.
