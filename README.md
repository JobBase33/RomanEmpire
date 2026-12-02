# Roman Tycoon

Tap-to-collect idle tycoon for Android (iOS later), built with Godot 4.
The design lives in [docs/blueprint.md](docs/blueprint.md). This is Phase 1: the foundation with placeholder art.

## Run it

1. Install Godot 4.4 or newer (standard build, not .NET). Tested on 4.4.1 and 4.7.
2. Open Godot, choose **Import**, pick this folder's `project.godot`.
3. Press **F5**. A portrait window opens with the starting village.

The mouse acts as a finger: click to tap, drag to pan, wheel to zoom.

## Run the tests

```bash
godot --headless -s tests/run_tests.gd
```

About 200 checks of the game math. They read expected numbers from `data/`, so they keep passing when balance changes. The last test plays a whole new game honestly and prints how long the village takes.

## Where things are

| Path | What |
| --- | --- |
| `data/game.json` | Starting resources, builder count, 12-hour timer limit, autosave interval, look milestones, villager cap |
| `data/resources.json` | The six resources |
| `data/building_types.json` | Per type: output, storage, upgrade cost, growth values, hand-tuned level overrides |
| `data/hires.json` | Hire slot levels, hire costs, output bonus |
| `data/gating.json` | What each city center level requires |
| `data/unlocks.json` | Which center level opens each building type, the collect-all button, and the next building in a group |
| `data/cities/village.json` | The village layout: buildings, their fixed grid positions (hidden until bought from the Build menu), art set |
| `scripts/game_state.gd` | All game state and math. The screen only reads from it |
| `scripts/game_data.gd` | Loads and checks the data files |
| `scripts/save_store.gd` | The save file, its backup, and version migration |
| `scripts/art_loader.gd` | The art contract |
| `scripts/ui/` | The screen. No game math |

To change balance, edit the JSON and restart. Mistakes in the data (an unknown resource, a missing field) are reported in Godot's Output panel at startup.

## Art

Drop files at `art/<art set>/<building type id>_L<NN>.png`, for example `art/village/farm_L01.png`.
NN is `01`, `04`, `07` or `10`: levels 1-3 use L01, 4-6 use L04, 7-9 use L07, level 10 uses L10.
Type ids are the keys in `data/building_types.json` (`city_center`, `farm`, `market`, `lumber_camp`, `quarry`).
A missing file shows a colored box with the building name.
Images are scaled to the width of the building's footprint and stand on its bottom corner.

## Save file

One JSON file, `user://save.json` (on desktop: Godot's **Project > Open User Data Folder**).
Delete it to start over. It is written every 30 seconds and when the app goes to the background, with the previous copy kept as `save.json.bak`.

## Before the first Android export

Check that the files under `data/` end up in the build. If the exported game starts with data errors, add `data/*` to **Export > Resources > Filters to export non-resource files**.
