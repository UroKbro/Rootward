# SDD ledger — plan: /root/rootward/docs/plans/2026-11-28-full-game.md
Spec: /root/rootward/docs/spec.md
Branch: feature/full-game (scratch repo in /root/rootward; NOT NK's repo — NK's copy at ~/Rootward on their Mac is updated by copying files, never committed by us)

## Pre-flight scan
| Pair / task | Shared file/interface | Finding |
|---|---|---|
| T1 -> T2 | scanner tree dict -> floorgen/mobgen inputs | consistent (dir node keys files/dirs/subtree_files) |
| T2 -> T3 | floorgen.generate dict -> game_world | consistent |
| T3 -> T4 | scripts/enemies.gd, game_world spawns | T3 keeps old enemies, T4 rewrites; ok |
| T3 -> T5 | boss floors / exit lock | T3 treats boss floors as normal until T5; ok |
| T5 -> T6 | boss drop weapon | T5 drops shards, T6 must switch boss drop to weapon pickup |
| T3/T6/T8 | keys 1/2/3 graphics vs weapons; Esc menu | conflict in timing |
| T7 -> T3 | Game.generate_bible hook, loading step 3 | consistent |
| T8 -> T4/T5/T6/shards | Audio.sfx call sites | T8 replaces blip; ok |
| each task self-consistency | tests vs code | consistent |

Ruling: T6 removes the 1/2/3 graphics keys and uses 1-4 for weapons; graphics stays in the Esc menu until T8 rebuilds it — avoids double binding — cost if wrong: trivial rebinding.
Ruling: scratch git repo + feature branch instead of a worktree (single checkout, no other work in flight) — cost if wrong: none.
Ruling: NK asked explicitly for subagent-driven development; proceeding without checkpoints.

## Tasks
Task 1: complete (commits bddccff..934c05d, review clean; minors parked: symlink test, hidden-subtree names in digest -> fix in final wave)
Plan amended at NK request (msg 7:43 PM): tasks 2b, 9, 10, 11 added; task 8 extended (mac .app export, final SFX list).
Ruling: dispatch order 1,2,2b,3,4,5,6,9,10,11,7,8 — UI kit before menus, controller after all inputs exist, audio/deploy last — cost if wrong: minor rework.
Task 2: complete (commits e8e749a..44a2fbd, review clean; minors parked: boss exit 0.6 guarantee, boss family from subtree when no direct files -> final wave)
Task 2b: minor (deferred): hover sound fires twice (mouse_entered + focus_entered)
Task 2b: minor (deferred): slant_stylebox dead min/max logic; kit_title per-frame color override; assert-stripped size snap undocumented
Task 2b: fix round 1/5 (1 addressed, 0 open; commits c4b8e30..5a44ae5)
Task 2b: complete (commits 44a2fbd..5a44ae5, review clean)
Task 3: Ruling: recent-folders list may show the user's own picked path (they chose/typed it; local-only UI) — exempt from hidden masking — cost if wrong: one-line mask later.
Task 3: minor (deferred): game_world._ready main-thread build unprofiled on 40x40; no scan cancel flag; floors written from worker thread by convention; kills_needed epsilon comment; set_era no-op
Task 3: fix round 1/5 (1 addressed, 0 open; commits 9da3b60..cb00b55)
Task 3: minor (deferred): "." / ".." relative root counted hidden
Task 3: complete (commits 5a44ae5..cb00b55, review clean)
Task 4: Ruling: promote two minors into fix round (MAX_ALIVE counting non-quota extras; swarm group quota counted on last member death) — both are progress soft-lock risks for players — cost if wrong: small extra diff.
Task 4: minor (deferred): contact damage relies on player invuln; shields never expire; chasers lack pathfinding
Task 4: fix round 1/5 (3 addressed, 0 open; commits 8e18493..71c5171)
Task 4: complete (commits cb00b55..71c5171, review clean)
