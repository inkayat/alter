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
(`skills/external.lock`) into `~/.agents/skills`. It puts **nothing on PATH**: the
name `alter` may already belong to another tool on the machine, so the command is
always called by path (`~/Developer/tools/alter/bin/alter`), and tasks use
`~/.agents/skills/alter/scripts/lesson`. `./install.sh --uninstall` removes exactly
the links this checkout owns.

On a FirstMate machine you do not need to do any of this by hand:
firstmate-config's `install.sh` (and so `fm update`) clones this repository into
`ALTER_ROOT` (default `~/Developer/tools/alter`) when it is missing and runs this
installer. `fm update` fast-forwards it together with FirstMate and
firstmate-config (same guards: clean, an upstream, no local-only commits);
`bin/alter update` does the same for alter alone. Running crewmates keep the
skill they loaded; new tasks get the new one.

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
miss during a task ──► scripts/lesson note ──► local observation file (one per class, this machine)
                                                │ distinct task ids counted
                    2 distinct tasks, or 1 irreversible ──► "threshold: reached"
                                                │
Captain opens a learn task on this repo ──► one rule in SKILL.md §5 + evals/scenarios/L-nnn.json
                                                │
                     PR ──► lesson gate labels it ──► lesson:pure-add  (one rule added or sharpened, with its eval)
                                                  └─► needs-human     (anything else, with the reasons)
                     a person reviews and merges; nothing merges itself
```

The design follows the self-improvement loop of
[senior-engineering-partner](https://github.com/bjgreenberg/senior-engineering-partner):
instances are counted on disk rather than remembered, two instances make a pattern,
an irreversible cost needs only one, every rule ships with an eval that would have
caught the original miss, one rule per PR, the loop may add or sharpen but never
relax, and a person approves every rule. `scripts/lesson_gate.py` only tells the
reviewer which kind of change it is.

**Observations stay on the machine.** Worker output can carry project names, paths
or customer data, and this repository is public, so the default store is a file
under `~/.local/state/alter`. firstmate-config's `fm-retro-scan` records most of them
mechanically from FirstMate's fleet ledger, and keeps the Captain's own lessons
in a separate local namespace (`--repo local/captain`).

```sh
~/.agents/skills/alter/scripts/lesson list          # open observations (reuse a slug)
~/.agents/skills/alter/scripts/lesson note "<trigger>" --class <slug> --task <id> --evidence "<what, cost>" [--irreversible]
~/.agents/skills/alter/scripts/lesson show <slug>   # evidence and threshold, for a learn task
~/.agents/skills/alter/scripts/lesson next-id       # next free L-nnn
```

`--shared` (or `ALTER_LESSON_SHARED=1`) counts across machines as GitHub issues in
this repository instead. Only issues and comments by trusted accounts count
(`ALTER_LESSON_TRUSTED`, default the repository owner), so a stranger's comment can
neither add to a count nor reach a learn task. Use it only with a private
repository or with evidence you are willing to publish.

## One-time setup

1. **Repository settings → Actions → General:** workflow permissions *Read and
   write*, so the lesson gate can label PRs and the observations workflow can
   close shared issues. Nothing merges itself, so branch protection can require
   your review.
2. **Register this repo as a FirstMate project** on each Captain machine, so a
   learn task has a project to run in and ships through FirstMate's normal
   direct-PR flow.
3. **Optional live evals** on the home server's self-hosted runner: give the runner
   the label `alter-evals`, then set repository variables `ALTER_LIVE_EVALS=true` and
   `ALTER_EVAL_CMD` (for example `claude -p`). A pure-add lesson PR then also runs
   its own eval and the core evals, so you see the result before you merge.

## Layout and checks

| Path | What |
| --- | --- |
| `skills/alter/` | the core skill and mode references |
| `skills/qa-acceptance/` | live, screenshot-backed acceptance QA (moved from firstmate-config) |
| `skills/external.lock` | shared skills pinned by commit |
| `evals/` | scenario schema and scenarios (`core-*` for always-on rules, `L-nnn` per learned rule) |
| `scripts/check.py` | structural checks (CI and `alter check`) |
| `scripts/lesson_gate.py` | labels a PR as a pure add/sharpen lesson or not; merges nothing |
| `scripts/run-evals.py` | opt-in live evals (`ALTER_EVAL_CMD`) |
| `tests/` | offline tests: install/uninstall, lesson counting (local and fake gh), lesson gate |

```sh
python3 scripts/check.py && for t in tests/*.sh; do /bin/bash "$t" || break; done
```
