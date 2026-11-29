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

| Action | Keyboard and mouse | Controller (Xbox naming; PlayStation and Switch Pro work too) |
|---|---|---|
| Move / look | WASD / mouse | left stick / right stick |
| Jump / dash | Space / Shift | A / B or left stick click |
| Shoot / melee | left click / F | RT / RB |
| Alt-fire (or melee) | right click | R3 |
| Abilities | Q, E, R | LB, Y, LT |
| Switch weapon | wheel or 1-4 | D-pad left / right |
| Camera 1st / 3rd | V | D-pad up |
| BUILD (loadout) | Tab | D-pad down |
| Interact | G | X |
| Hide HUD | H | Select |
| Pause menu | Esc | Start |
| Fullscreen | F11 (or Cmd+Ctrl+F on a Mac) | (menu toggle) |

Menus work with the d-pad or stick and A / B. The pause menu (Esc) has GRAPHICS (Low / Medium / High, window
mode, FOV, camera), AUDIO (master, music, sfx), INPUT (sensitivity, rumble), BUILD and CONTROLS pages, and
QUIT TO MENU. The same settings are on the main menu under SETTINGS. They are saved in `settings.cfg` in the
game's user data folder.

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

## Run it

From source (needs Godot 4.5 or newer, the standard version, not .NET, from godotengine.org):

1. Open Godot, click Import, and pick this folder's `project.godot`.
2. Press F5 (or the Play button).

Or from a terminal: `godot --path /path/to/rootward`.

As an app: see `docs/DEPLOY.md` to export a macOS `.app` (universal, ad-hoc signed), a Windows build and a
Linux build, and to ship them on itch.io.

## Sound

The game ships with quiet placeholder sound effects and silent music. To use real audio, drop files into
`audio/sfx/` and `audio/music/` using the names listed in `audio/README.md`. They are picked up automatically once imported: after dropping audio files into `audio/sfx/` or `audio/music/`,
open the project in the Godot editor once so it imports them, then re-export the build.

## Local story model (optional)

The loading screen can ask a model on your own machine to write the run's story. It is optional: with no
model running, the game uses a built-in offline story and nothing else changes.

1. Install Ollama from ollama.com and start it (it listens on `127.0.0.1:11434`).
2. Pull a small model: `ollama pull llama3.2:3b`.
3. Start a run. The loading screen finds the model by itself.

To change the model, edit the `[llm]` section of `settings.cfg` in the user data folder (`model`,
`endpoint`). The endpoint must be on this computer (`127.0.0.1`, `localhost` or `::1`); the game refuses any
other address, so nothing is ever sent off the machine. Only folder and file names, sizes and dates are
shared with the model; file contents are never read.

## Tests

    godot --headless --path . -s res://tests/run_tests.gd

## Automated screenshots

    godot --path . -- --shots=/absolute/output/dir
    godot --path . -- --autostart=/absolute/folder --shots=/absolute/output/dir

The first saves `menu.png` and quits. With `--autostart` it also saves `loading.png`, then
renders fixed views of the first floor (spawn at each preset, combo HUD, third person, exit
portal, the four wall themes, UI kit, pause menu, end screen) and quits. `--autostart` alone
skips the menu and starts a run on that folder.
