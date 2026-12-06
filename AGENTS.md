# Project agent memory

- `README.md` is the source of truth for what alter is, install/update, modes and
  the learning loop. Read it first.
- `skills/alter/SKILL.md` is always loaded by every crewmate: keep it under the
  line limit in `scripts/check.py`, put detail in `references/`, and never add text
  that does not change worker behaviour.
- Learned rules (SKILL.md section 5) change only through learn tasks
  (`skills/alter/references/learning-loop.md`): one rule per PR with its
  `evals/scenarios/L-nnn.json`. `scripts/lesson_gate.py` is the mechanical
  definition of "adds or sharpens"; changing the gate, the workflows, the core
  sections or a rule's meaning is human work.
- `install.sh` never rewrites a link it cannot prove is its own; `--verify` is
  read-only and exits 1 on any drift. Shell scripts must run under macOS
  `/bin/bash` 3.2 (no associative arrays, `mapfile` or `${x,,}`).
- Tests: `python3 scripts/check.py`, then `tests/*.sh` (offline, temp HOME,
  fake `gh`; `tests/fixture.bash` is the shared fixture).
