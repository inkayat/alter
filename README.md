# alter

A self-improving worker agent for delegated coding tasks. FirstMate (through
[firstmate-config](https://github.com/inkayat/firstmate-config)) sends every
crewmate here: the brief says "read `~/.agents/skills/alter/SKILL.md` and follow it",
names a mode, and alter supplies the discipline. alter does tasks; it does not
orchestrate them.

It is plain [Agent Skills](https://agentskills.io) content plus a small command, so
it works the same under Pi, OMP, Claude Code or any harness that can read a file.

## Install

```sh
git clone https://github.com/inkayat/alter ~/Developer/tools/alter
~/Developer/tools/alter/install.sh          # --verify for a read-only drift report
```

This links `skills/alter`, `skills/qa-acceptance` and the pinned shared skills
(`skills/external.lock`) into `~/.agents/skills`, and `bin/alter` into
`~/.local/bin`. On a FirstMate machine you do not need to do this by hand:
firstmate-config's `install.sh` (and so `fm update`) clones this repository into
`ALTER_ROOT` (default `~/Developer/tools/alter`) when it is missing and runs this
installer.

`fm update` fast-forwards this checkout together with FirstMate and
firstmate-config (same guards: clean, an upstream, no local-only commits) and
reconciles it. `alter update` does the same for alter alone. Running crewmates
keep the skill they loaded; new tasks get the new one.

## Modes

| Mode | For | Reference |
| --- | --- | --- |
| `build` | features, refactors, tests, docs, UI | [build.md](skills/alter/references/build.md) |
| `fix` | bugs and failing checks, reproduction first | [fix.md](skills/alter/references/fix.md) |
| `review` | one independent review of a finished diff | [review.md](skills/alter/references/review.md) |
| `qa` | live proof against the acceptance (uses `qa-acceptance`) | [qa.md](skills/alter/references/qa.md) |
| `research` | answers from primary sources outside the repo | [research.md](skills/alter/references/research.md) |
| `learn` | turn a counted observation into a rule | [learning-loop.md](skills/alter/references/learning-loop.md) |

The always-loaded core ([SKILL.md](skills/alter/SKILL.md)) holds the rules every
mode shares, the report block, the learning trigger and the learned rules.

## How alter improves itself

```
miss during a task ──► alter lesson note ──► GitHub issue [obs:<slug>] (one per class)
                                                │ evidence comments, distinct task ids counted
                    2 distinct tasks, or 1 irreversible ──► "threshold: reached"
                                                │
Captain opens a learn task on this repo ──► one rule in SKILL.md §5 + evals/scenarios/L-nnn.json
                                                │
                     PR ──► lesson gate ──► only adds or sharpens one rule with its eval?
                                   yes ──► checks (+ live evals) pass ──► merges itself, closes the issue
                                   no  ──► needs-human label, a person decides
```

The design follows the self-improvement loop of
[senior-engineering-partner](https://github.com/bjgreenberg/senior-engineering-partner):
instances are counted on disk rather than remembered, two instances make a pattern,
an irreversible cost needs only one, every rule ships with an eval that would have
caught the original miss, one rule per PR, and the loop may add or sharpen but never
relax. The difference is consent: here a pure add/sharpen merges itself after checks
(`scripts/lesson_gate.py` decides mechanically), while deleting, rewording or
carving an exception out of a rule always waits for a human.

Most observations are recorded mechanically: firstmate-config's `fm-retro-scan`
reads FirstMate's fleet ledger every few hours and notes worker-craft lessons
here. The same command also keeps the Captain's own lessons, locally on each
machine (`ALTER_LESSON_LOCAL=1 ... --repo local/captain`); those become lines in
that machine's `data/captain.md`, not PRs.

```sh
alter lesson list                         # open observations (reuse a slug before adding one)
alter lesson note "<trigger>" --class <slug> --task <task id> --evidence "<what, cost>" [--irreversible]
alter lesson show <slug>                  # evidence and threshold, for a learn task
alter lesson next-id                      # next free L-nnn
```

Without a signed-in `gh`, observations fall back to `~/.local/state/alter`, local to
that machine.

## One-time setup

1. **Repository settings → Actions → General:** workflow permissions *Read and
   write*, and *Allow GitHub Actions to create and approve pull requests*. If `main`
   is protected, the lesson gate's merge must be allowed (no required human review
   for it), or every lesson waits for you.
2. **Register this repo as a FirstMate project** on each Captain machine, so a
   learn task has a project to run in and ships through FirstMate's normal
   direct-PR flow.
3. **Optional live evals** on the home server's self-hosted runner: give the runner
   the label `alter-evals`, then set repository variables `ALTER_LIVE_EVALS=true` and
   `ALTER_EVAL_CMD` (for example `claude -p`). An eligible lesson then also has to
   pass its own eval and the core evals before it merges.

## Layout and checks

| Path | What |
| --- | --- |
| `skills/alter/` | the core skill and mode references |
| `skills/qa-acceptance/` | live, screenshot-backed acceptance QA (moved from firstmate-config) |
| `skills/external.lock` | shared skills pinned by commit |
| `evals/` | scenario schema and scenarios (`core-*` for always-on rules, `L-nnn` per learned rule) |
| `scripts/check.py` | structural checks (CI and `alter check`) |
| `scripts/lesson_gate.py` | add/sharpen-only classifier behind auto-merge |
| `scripts/run-evals.py` | opt-in live evals (`ALTER_EVAL_CMD`) |
| `tests/` | offline tests: install, lesson counting (fake gh), lesson gate |

```sh
python3 scripts/check.py && for t in tests/*.sh; do /bin/bash "$t" || break; done
```
