# Rootward

A folder-born raycaster roguelike: pick a folder, a local model writes its story,
fight your way up to the root. See the plan doc for the full design.

## Current state: milestone M0 (renderer test)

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

Controls: WASD to move, mouse to look, Space to jump, Shift to dash, Esc for the graphics menu,
1/2/3 for Low/Medium/High, and [ ] to scrub the era from retro to modern.

## Automated screenshots

    godot --path . -- --shots=/absolute/output/dir

This renders 8 fixed views (presets, occlusion, era) and quits.
