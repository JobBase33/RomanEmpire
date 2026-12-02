# Roman Tycoon

Tap-to-collect idle tycoon for Android (iOS later), built with Godot 4.
The design lives in [docs/blueprint.md](docs/blueprint.md). All four launch cities are playable with placeholder art.

## Run it

1. Install Godot 4.4 or newer (standard build, not .NET). Tested on 4.4.1 and 4.7.
2. Open Godot, choose **Import**, pick this folder's `project.godot`.
3. Press **F5**. A portrait window opens with the starting village.

The mouse acts as a finger: click to tap, drag to pan, wheel to zoom.

## Run the tests

```bash
godot --headless -s tests/run_tests.gd
```

About 450 checks of the game math. They read expected numbers from `data/`, so they keep passing when balance changes. The last test plays a whole new game as a casual player (eight short visits a day) and prints the day each city opens, which is the number to watch when tuning balance.

## Where things are

| Path | What |
| --- | --- |
| `data/game.json` | Starting resources, builder count, 12-hour timer limit, autosave interval, look milestones, villager cap, grid tile size |
| `data/resources.json` | The six resources |
| `data/building_types.json` | Per type: output, storage, upgrade cost, growth values, hand-tuned level overrides, special effects (forge input, road bonus, housing villagers, barracks strength), footprint in tiles, and sprite scale and offset |
| `data/hires.json` | Hire slot levels, hire costs, output bonus, extra slots from housing |
| `data/gating.json` | What each city center level requires (`default` applies to every city) |
| `data/unlocks.json` | Which center level opens each building type, the collect-all button, and the next building in a group |
| `data/cities/<city>.json` | One file per city, all in grid cells: road tiles, each building's cell (hidden until bought from the Build menu), wall, river, aqueduct, decorations, scenery, plus art set and economy scale |
| `scripts/game_state.gd` | All game state and math. The screen only reads from it |
| `scripts/game_data.gd` | Loads and checks the data files |
| `scripts/save_store.gd` | The save file, its backup, and version migration |
| `scripts/art_loader.gd` | The art contract |
| `scripts/iso_grid.gd` | The one isometric grid: `grid_to_screen()` and its inverse. Everything on the map is placed through it |
| `scripts/city_layout.gd` | Reads a layout as tiles and checks it for overlaps and gaps |
| `scripts/ui/` | The screen. No game math |

To change balance, edit the JSON and restart. Mistakes in the data (an unknown resource, a missing field) are reported in Godot's Output panel at startup.

## Art

Drop files at `art/<art set>/<building type id>_L<NN>.png`, for example `art/village/farm_L01.png`.
NN is `01`, `04`, `07` or `10`: levels 1-3 use L01, 4-6 use L04, 7-9 use L07, level 10 uses L10.
Art sets are `village`, `capua`, `ostia` and `rome`.
Type ids are the keys in `data/building_types.json`: `city_center`, `farm`, `market`, `lumber_camp`, `quarry`, `iron_mine`, `forge`, `housing`, `barracks`, `tower`. Roads have no image; they are drawn as streets.
A missing file shows a stand-in drawn with shapes (a columned hall, a striped stall, tents and so on). Which stand-in a type uses is its `look` in `data/building_types.json`.
Images are scaled to the width of the building's footprint and stand on its bottom corner.

A city with no picture of its own for a building borrows the one from the `fallback_art_set` in `data/game.json` (the village), so new art shows up in every city until that city gets its own.

`tools/cutout.py` prepares a raw image: it removes a flat background if the image has no transparency, crops tight and saves a PNG. `art/village/canva_manifest.csv` records which Canva image each village building came from.

## The city grid

The map is one isometric grid of tiles (`grid` in `data/game.json`, 128 by 74 pixels). The tile is a little taller than 2:1 because the building art is drawn at 30 degrees; at this size its walls run parallel to the roads. Set `tile_height` to 64 for an exact 2:1 grid.

- **Footprints:** each building type has a `footprint` in tiles in `data/building_types.json` (city center 3 by 3, towers 1 by 1, the rest 2 by 2).
- **Sprites:** an image is scaled so its width equals the width of its footprint, and stands on the footprint's front corner.
- **Fine-tuning:** each type has `"sprite": { "scale": 1.0, "offset": [0, 0] }`. Scale multiplies the width; offset moves the image in pixels (x right, y down). To tune one look only, add `"levels": { "L07": { "scale": 0.95, "offset": [0, 4] } }` inside it.
- **Layouts:** a city file lists road tiles and the top cell of each building. Blocks between roads are sized to their buildings; leftover tiles hold decorations. Land for buildings not yet bought is planted with the kinds listed under `overgrowth` until it is built on.
- **Checking:** press **G** in the game (or Menu > Grid overlay) to draw the grid, every footprint (yellow when built, blue when not), each anchor (pink dot) and sprite box (white), with overlaps in red and a list of anything wrong. The same checks run at startup and in the tests.

A new city needs only a new layout file and its id in the `cities` list in `data/game.json`.

A city with no picture of its own for a building borrows the one from the `fallback_art_set` in `data/game.json` (the village), so new art shows up in every city until that city gets its own.

`tools/cutout.py` prepares a raw image: it removes a flat background if the image has no transparency, crops tight and saves a PNG. `art/village/canva_manifest.csv` records which Canva image each village building came from.

The map is true isometric: streets and plot edges run at 30 degrees. Draw buildings at that angle (the usual "isometric" setting) and their walls will be parallel to the streets.

Optional extras, each with a drawn placeholder when missing:

- Scenery outside the walls: `art/<art set>/scenery_tree.png`, `scenery_pine.png`, `scenery_bush.png`, `scenery_rock.png`
- Decorations inside the city: `art/<art set>/decor_cypress.png`, `decor_statue.png`, `decor_eagle.png`, `decor_brazier.png`, `decor_banner.png`, `decor_tent.png`, `decor_barrel.png`
- Villagers: `art/villagers/villager_01.png` to `villager_05.png` (the count is `villagers.kinds` in `data/game.json`), drawn facing right

## Save file

One JSON file, `user://save.json` (on desktop: Godot's **Project > Open User Data Folder**).
Delete it to start over. It is written every 30 seconds and when the app goes to the background, with the previous copy kept as `save.json.bak`.

## Before the first Android export

Check that the files under `data/` end up in the build. If the exported game starts with data errors, add `data/*` to **Export > Resources > Filters to export non-resource files**.
