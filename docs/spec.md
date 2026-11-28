# Rootward spec (binding)

Source: the "Rootward" plan doc reviewed with NK (Nov 25-27), plus NK's requests in thread.

## Game
Folder-born raycaster roguelike. Player picks a folder on their computer (read-only). The folder's
structure deterministically decides floors, enemies and bosses; a local LLM (Ollama, localhost only)
only writes flavor text (world name, floor names, boss names/titles/intro lines). Player starts deep
in the folder tree and fights UP through each parent directory toward the chosen root, where the final
boss waits. Each folder = a different run. Same folder = same layout (seeded by a hash of the path).

## Structure mapping (deterministic)
- Each directory on the path from start dir to root = one floor. Layout seeded from hash of its path.
- Start dir = descend from root, always into the child with the largest subtree file count, until a
  leaf or depth cap 12.
- Number of files in a directory -> floor size / room count (log scale).
- Boss floors: every 3rd floor counted from the start (floors 2, 5, 8 ... 0-based index i where
  i % 3 == 2) and ALWAYS the final root floor.
- File extension family -> enemy family:
  scripts (.py .js .ts .sh .cs .gd .rb .go .rs .java .c .cpp .h .lua .php .swift .kt) -> "Scriptling":
    ranged, fires slow projectiles.
  images (.png .jpg .jpeg .gif .bmp .webp .svg .psd .tiff .heic) -> "Glint": blinks (short teleports).
  audio/video (.mp3 .wav .ogg .flac .m4a .mp4 .mov .mkv .avi .webm) -> "Echo": pulses AOE rings.
  archives (.zip .7z .tar .gz .rar .dmg .iso .jar) -> "Hoarder": tanky, splits into 2 small on death.
  documents (.pdf .doc .docx .txt .md .rtf .odt .pages .key .ppt .pptx .xls .xlsx .numbers) -> "Scribe":
    keeps distance, shields nearby allies.
  logs/data (.log .csv .json .xml .yml .yaml .toml .ini .cfg .db .sqlite .plist) -> "Swarm": fast, weak, many.
  executables/libs (.exe .app .dll .so .dylib .bin .msi .pkg .deb .apk) -> "Elite": strong melee chaser.
  anything else / no extension -> "Glitch": the existing chaser.
- File size -> enemy HP and scale multiplier (bounded). Old mtime (> 2 years) -> "Dormant" (slower,
  +HP); recent (< 30 days) -> "Fresh" (faster).
- Hidden entries (name starts with ".") are counted but their names are never shown or sent anywhere.

## Privacy (hard rules)
- Never write, move, rename or delete anything inside the chosen folder. Only read directory listings
  and file metadata (name, extension, size, mtime). Never read file contents.
- Always skip (do not descend, do not list names): .ssh .gnupg .aws .kube .docker .git node_modules
  Library .Trash, any dir/file whose name contains "keychain", "password", "secret", "token", "credential",
  and files ending .pem .key .p12 .pfx .env .kdbx .
- Scan caps: 50,000 entries total and depth 12; must report progress and never hang.
- LLM endpoint must be http://127.0.0.1 or http://localhost; anything else refused in code. No other network.
- Model output is display text only, never executed. Validate against schema; fall back to a template
  generator if Ollama is missing, slow (timeout 45 s) or returns invalid JSON. Game is always playable offline.

## Art style (NK's decisions)
- ONE retro pixel style for everything: all 3D goes through shaders/pixel_palette.gdshader (Neon Arcade
  palette, scripts/palette.gd). No bloom/glow, no glossy/metallic/realistic materials. Meshes use toon
  diffuse, no specular. Sprites are procedural pixel images, nearest filtering.
- UI uses the Silkscreen pixel font (fonts/), sizes multiples of 8, palette colors, outlined text.
- Health bar style is already established in scripts/hud.gd (heart badge, slanted segmented bar).

## Feel
- Smooth movement, dash 1.5 s cooldown, 1st/3rd person toggle (V). Combo/score/rank dopamine loop.
- Graphics presets Low/Medium/High (scripts/graphics_settings.gd) only change sharpness/effects.

## Audio
- NK will supply SFX and music later. Code must load them from res://audio/sfx/<name>.(ogg|wav|mp3) and
  res://audio/music/<name>.(ogg|mp3) if present, else use generated placeholder sounds. Volumes in settings.

## Deployment target
- macOS (Apple Silicon) first; Windows/Linux export presets too. NK commits; Claude never commits to NK's repo.

## Added by NK (Nov 27, 7:43 PM)
- Ships as a real app window (Mac .app first) that can go fullscreen (F11 / Cmd+Ctrl+F / menu toggle),
  resizable window, remembers mode.
- Full controller support (Xbox/PlayStation/Switch Pro via Godot joypad): move/look sticks, triggers
  shoot/melee, all menus navigable with d-pad/stick + A/B, on-screen prompts switch between keyboard and
  controller glyphs (drawn as pixel text badges, e.g. [A] [RT]).
- Melee weapons in addition to guns.
- Upgrades, kept NOT confusing: exactly three in-run kinds plus one meta tree:
  ITEMS (passive stat pickups, stack), CHARMS (equip max 3, each one clear effect), ABILITIES (2 slots,
  Q/E or LB/RB, cooldown-based, from the plan's ability pool). TALENTS = a small permanent unlock tree
  bought between runs with "bits" earned from score. Every upgrade shows a one-line plain description.
- One UI style used everywhere (menus, HUD, loading, pause, upgrade picks, end screens), expanded
  consistently: pixel panels with slanted corners, palette borders, Silkscreen font.
- Custom skins: player character skins (palette swaps + shapes), weapon tints, crosshair styles; unlocked
  with bits or achievements, chosen in a LOCKER menu.
- SFX names (final list): shoot_ping, shoot_scatter, beam_loop, compress_charge, compress_boom,
  melee_swing, melee_hit, enemy_hit, enemy_die, enemy_shoot, player_hurt, player_die, shield_break,
  jump, land, dash, footstep, shard, combo_up, rank_up, item_pickup, charm_equip, ability_ready,
  ability_use, level_up, portal_open, portal_enter, boss_intro, boss_phase, boss_die, door_seal,
  ui_hover, ui_click, ui_back, menu_open. Music: menu, floor, boss, victory, loading.

## Added by NK (Nov 27, 8:48 PM) — planned, not built yet
- A story centered on the run: narrative arc from the start folder up to the root (intro, per-floor
  story beats, boss confrontations, ending), from the LLM bible with an offline fallback.
- Per-stage scoring: results card after each floor: style points (rank/combo), clear time with par-time
  bonus, kills, shards, no-hit bonus, melee bonus, secrets; letter grade per stage and a run total.
- A cool animated start screen and cool animated loading screens (story/lore between floors).
