# CLAUDE.md — Flatline

Repo-specific notes only. Standards: [`../CLAUDE.md`](../CLAUDE.md) and [`../../CLAUDE.md`](../../CLAUDE.md).

- Recipes: `just run`, `just edit`, `just test`, `just import`, `just launch`.
- Game logic lives in `scripts/logic/` as node-free `RefCounted`/`Resource` scripts, unit-tested in `tests/unit/`. Scenes and node scripts stay thin.
- CI bumps `EXPECTED_SCRIPTS` in `.github/workflows/ci.yml` whenever a test script is added.
- Tracking: GitHub issues in Crawford-Young/flatline.
