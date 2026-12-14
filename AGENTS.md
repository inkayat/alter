# Project agent memory

- `README.md` is the source of truth for what alter is, install/update, modes and
  the learning loop. Read it first.
- `skills/alter/SKILL.md` is always loaded by every crewmate: keep it under the
  line limit in `scripts/check.py`, put detail in `references/`, and never add text
  that does not change worker behaviour.
- Learned rules (SKILL.md section 5 and the topic files it indexes in
  `skills/alter/references/learned/`) change only through learn tasks
  (`skills/alter/references/learning-loop.md`): one rule per PR with its
  `evals/scenarios/L-nnn.json`, merged by a person. `scripts/lesson_gate.py`
  only labels whether a PR is a pure add/sharpen; nothing merges itself.
- Observations are local files by default; `--shared` (GitHub issues) counts
  only trusted authors. This repository is public: never put task data in it.
- Nothing is installed on PATH (`alter` can be another tool's name); call
  `bin/alter` by path, tasks use `skills/alter/scripts/lesson`.
- `install.sh` never rewrites a link it cannot prove is its own; `--verify` is
  read-only and exits 1 on any drift. Shell scripts must run under macOS
  `/bin/bash` 3.2 (no associative arrays, `mapfile` or `${x,,}`).
- Tests: `python3 scripts/check.py`, then `tests/*.sh` (offline, temp HOME,
  fake `gh`; `tests/fixture.bash` is the shared fixture).
