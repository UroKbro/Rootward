# Rootward

A folder-born raycaster roguelike: pick a folder, a local model writes its story,
fight your way up to the root. See the plan doc for the full design.

## Current state: M0 renderer + M0.5 "Neon Arcade" art pass

- One art style everywhere: `shaders/pixel_palette.gdshader` pixelates the whole 3D view and
  maps every pixel to the Neon Arcade palette (`scripts/palette.gd`). No bloom, no glossy materials.
- First-person and third-person camera (press V). Third person is an over-the-shoulder chase cam
  that won't clip through walls.
- First loop: collect data shards (`scripts/shards.gd`), chain them inside 2.5 s for a combo
  multiplier, with pixel bursts, a screen flash, a rising blip and floating "+points" popups.
- HUD (`scripts/hud.gd`): rolling score, combo meter, dash meter (1.5 s cooldown), crosshair.

### M0 details

- `shaders/raycast_world.gdshader`: the retro layer. A per-pixel DDA raycaster on a
  full-screen quad. It snaps to a low-res pixel grid, quantizes and dithers the palette,
  takes "light spill" from modern lights, and **writes real depth**.
- Everything else (boss core, light orbs, crystals) is normal Godot 3D at native
  resolution, hidden correctly behind raycast walls.
- `scripts/graphics_settings.gd`: Low / Medium / High presets (autoload `Graphics`),
  saved to `user://settings.cfg`. They also drive the era gradient (retro to modern).
- `scripts/player.gd`: a basic movement controller. M1 replaces it.

## Run it on a Mac

1. Install Godot 4.5 or newer (standard version, not .NET) from godotengine.org.
2. Open Godot, click Import, and pick this folder's `project.godot`.
3. Press F5 (or the Play button).

Controls: WASD to move, mouse to look, Space to jump, Shift to dash, V to switch camera,
Esc for the graphics menu, and 1/2/3 for Low/Medium/High.

## Automated screenshots

    godot --path . -- --shots=/absolute/output/dir

This renders 7 fixed views (presets, occlusion, combo HUD, third person) and quits.
