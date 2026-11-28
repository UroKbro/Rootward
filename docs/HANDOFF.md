# HANDOFF — where we left off (Fri Nov 27, 8:48 PM PT)

NK stopped work for the day. Resume from here.

## State
- Branch built on: `feature/full-game` (in Claude's scratch copy); all finished work is copied into NK's
  repo (~/Rootward). NK commits; Claude never commits to NK's repo.
- Plan: `docs/plans/2026-11-28-full-game.md` (spec: `docs/spec.md`). Process: subagent-driven development
  (implementer per task -> task review -> fix loop -> ledger). Ledger copy: `docs/sdd-ledger.md`.
- Tests: `godot --headless --path . -s res://tests/run_tests.gd` -> PASS 54/54.
- Visual check: `godot --path . -- --autostart=/abs/fixture/folder --shots=/tmp/shots`.

## Done (reviewed)
1. Test harness, read-only folder scanner, digest
2. Floor generator + mob generator
2b. UI kit (one slanted pixel style)
3. Main menu + folder picker, threaded loading screen, floors, exit portal, end screens
4. Enemy families (scriptling, glint, echo, hoarder, scribe, swarm, elite, glitch) + projectiles

## In progress
5. Bosses — an implementer had started when work was stopped. Its unfinished, UNREVIEWED changes are saved
   in `docs/wip/task5-bosses-partial.patch` (NOT applied). Next session: either apply it
   (`git apply docs/wip/task5-bosses-partial.patch`), finish, test and review, or redo Task 5 from the brief.

## Remaining, in this order
5 (finish), 6 guns + pickups, 9 melee + items/charms/abilities, 10 controller + window/fullscreen,
11 skins/locker/talents, 7 Ollama story generation, 12 story arc + stage scoring + start/loading
screens (NEW), 8 audio + pause/settings + Mac .app export. Then the final whole-branch review and its
fix wave (deferred minors are listed in the ledger: symlink test, hidden-subtree names in digest, boss
family from subtree, game_world main-thread build time, scan cancel, chaser pathfinding, etc.).

## Waiting on NK
- Sound effects and music (names in `docs/spec.md`, "Added by NK"; drop into `audio/sfx/` and `audio/music/`).
- Feedback on whether the game now runs on the Mac.
