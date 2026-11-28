# Rootward

A folder-born raycaster roguelike: pick a folder, a local model writes its story,
fight your way up to the root. See the plan doc for the full design.

## How to play

1. Start the game. On the main menu, press **CHOOSE FOLDER** (or paste a path and press GO,
   or pick a recent folder).
2. The loading screen scans the folder (read-only: only names, sizes and dates; nothing is
   opened, written or sent anywhere), maps the floors and builds the first one.
3. You start in the deepest folder (always following the biggest subfolder) and fight your way
   up, one parent folder per floor, to the folder you chose. The HUD shows `FLOOR n/N  <NAME>`.
4. Each floor's exit portal is locked until you purge 70% of its glitches (the line under the
   floor name counts kills). Walk into the open portal to go up a floor.
5. Clear the root floor to win. If you die, you can retry the same folder or go back to the menu.
   Your score and best combo carry across floors within a run.

Same folder, same layout: floors are seeded from each folder's path.

## Controls

WASD move, mouse look, click shoot, Space jump, Shift dash (1.5 s cooldown), V switch
first/third person, Esc pause menu (graphics presets Low/Medium/High, resume, main menu).

## Structure

- `scenes/boot.tscn` (`scripts/ui/main_menu.gd`): title, folder picker, recent folders.
- `scenes/loading.tscn` (`scripts/ui/loading_screen.gd`): threaded scan and floor build with a
  segmented progress bar. Also shown between floors.
- `scenes/game.tscn` (`scripts/game_world.gd`): one floor built from `Game.current_floor()`.
- `scripts/game_state.gd`: the `Game` autoload (run path, floors, score, recent folders).
- `scripts/world/`: pure logic (scanner, digest, floor and mob generators), unit-tested.
- `scripts/ui/ui_kit.gd`: the one UI style used by every screen.
- `shaders/raycast_world.gdshader`: the raycast level layer (writes real depth so normal 3D
  meshes are hidden behind its walls). `shaders/pixel_palette.gdshader` pixelates the whole
  view into the Neon Arcade palette (`scripts/palette.gd`).

## Run it on a Mac

1. Install Godot 4.5 or newer (standard version, not .NET) from godotengine.org.
2. Open Godot, click Import, and pick this folder's `project.godot`.
3. Press F5 (or the Play button).

## Tests

    godot --headless --path . -s res://tests/run_tests.gd

## Automated screenshots

    godot --path . -- --shots=/absolute/output/dir
    godot --path . -- --autostart=/absolute/folder --shots=/absolute/output/dir

The first saves `menu.png` and quits. With `--autostart` it also saves `loading.png`, then
renders fixed views of the first floor (spawn at each preset, combo HUD, third person, exit
portal, the four wall themes, UI kit, pause menu, end screen) and quits. `--autostart` alone
skips the menu and starts a run on that folder.
