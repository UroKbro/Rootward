# Rootward audio: what to record and where to drop it

Drop files in and the game uses them automatically; nothing else to wire. Anything you leave out keeps its
quiet built-in placeholder (sound effects) or silence (music).

- Sound effects: `audio/sfx/<name>.ogg` (or `.wav`, `.mp3`). Order of preference: ogg, wav, mp3.
- Music: `audio/music/<name>.ogg` (or `.mp3`). Tracks loop. Tracks crossfade over about 0.8 seconds.
- Names are lower case with underscores, exactly as below. Keep effects short (under 1 second, except where noted) and
  normalised to around -6 dB peak; the game sets the final volume from the player's AUDIO settings.
- Open the project in Godot once (or run the game from the editor) so the files get imported. For a build, export again.
- The game limits how often each name can play (a shotgun will not stack twelve copies of one sound), and the game
  varies pitch slightly on a few of them (footsteps, hits). Record at normal pitch.

## Sound effects

| Name | What it is, and when it plays |
|---|---|
| `shoot_ping` | PING pistol fires. Short, bright. |
| `shoot_scatter` | SCATTER shotgun fires. Punchy burst. |
| `beam_loop` | PIPE beam is on. A seamless loop (it plays while the trigger is held and stops on release). |
| `compress_charge` | COMPRESS starts charging. A rising whine, up to about 1 second. |
| `compress_boom` | COMPRESS orb explodes. Big, low. |
| `alt_fire` | Any alt-fire shot (burst, slug, boomerang, split). |
| `melee_swing` | Melee weapon swings. A whoosh. |
| `melee_hit` | Melee swing connects. |
| `enemy_hit` | An enemy takes damage (not killed). Fires a lot, keep it tiny. |
| `enemy_die` | An enemy is destroyed. |
| `enemy_shoot` | An enemy or boss fires a bolt. |
| `player_hurt` | The player takes damage. |
| `player_die` | The player is down (CORRUPTED). Can be about 1 second. |
| `shield_break` | The shield pops and the next hit hurts. |
| `jump` | Jump (also used, pitched up, for a wall-kick). |
| `land` | Landing after a fall (also, pitched down, the slam-boots impact). |
| `dash` | Dash. |
| `footstep` | One step while running. Plays often, keep it very short. |
| `shard` | A data shard is collected. The game pitches it up as the combo climbs. |
| `combo_up` | Combo reaches a new multiple of 5. |
| `rank_up` | Style rank goes up. |
| `pickup` | Ammo, health orb or weapon pickup. |
| `item_pickup` | An upgrade item or melee weapon is picked. |
| `charm_equip` | A charm is chosen and equipped. |
| `ability_ready` | An ability cooldown finishes, or a new ability is chosen. |
| `ability_use` | An ability fires. |
| `level_up` | A talent is bought. |
| `portal_open` | The exit portal unlocks. |
| `portal_enter` | Stepping into the portal. |
| `boss_intro` | Boss fight starts. Can be 1 to 2 seconds. |
| `boss_phase` | Boss changes phase. |
| `boss_die` | Boss defeated. Can be 1 to 2 seconds. |
| `door_seal` | The boss arena seals. |
| `ui_hover` | Menu focus or hover moves. Very short and quiet; it fires on every button. |
| `ui_click` | Menu button pressed. |
| `ui_back` | Menu back or close. |
| `menu_open` | A menu or the pause screen opens. |
| `forge_buy` | Buying a Floor Forge upgrade. |
| `element_cryo` | CRYO chamber hit. |
| `element_volt` | VOLT chamber hit (electric arc). |
| `element_void` | VOID chamber hit. |
| `chest_open` | A chest opens. |
| `coin` | A Gold Scrap coin is collected. |
| `mine_arm` | A Mag-Mine is placed and arms. |
| `mine_boom` | A Mag-Mine explodes. |
| `rail_strike` | Orbital Rail-Strike lands. |
| `results_tick` | One tick of the score counting up on the results card. Very short; it repeats quickly. |
| `story_type` | One letter of story text typing. Extremely short. |
| `title_boot` | The start screen logo boots in. About 1 second. |

## Music (loops)

| Name | When it plays |
|---|---|
| `menu` | Main menu and start screen. |
| `floor` | During a floor. |
| `boss` | During a boss fight. |
| `victory` | The run is won (end screen). |
| `loading` | Loading screens between floors. |
