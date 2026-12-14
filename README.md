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
git clone https://github.com/inkayat/alter.git ~/Developer/tools/alter
~/Developer/tools/alter/install.sh          # --verify for a read-only drift report
```

This links `skills/alter`, `skills/qa-acceptance` and the pinned shared skills
(`skills/external.lock`) into `~/.agents/skills`. It puts **nothing on PATH**: the
name `alter` may already belong to another tool on the machine, so the command is
always called by path (`~/Developer/tools/alter/bin/alter`), and tasks use
`~/.agents/skills/alter/scripts/lesson`. Its machine-local directories are its
own (`~/.local/share/alter-agent` for the pack cache, `~/.local/state/alter-agent`
for observations), never a directory another tool called alter may use.
`./install.sh --uninstall` removes exactly the links this checkout installs: each
known name, only while it still points where this checkout put it. Your own
aliases, even into this checkout or the pack cache, stay. A name it needs that
something else already occupies is left alone and reported as a failure, so
`--verify` never passes without the skills alter needs. A pack that cannot
reach its pinned commit, or whose cached checkout has local changes or untracked
files (a missing `references` directory included), is reported and takes over
no link; a pin change never moves such a cache, and nothing in it is discarded.
Untracked files count whatever `status.showUntrackedFiles` says (`git -C <cache>
status --short --untracked-files=normal` lists what was found). The report gives
one remedy that keeps everything before anything is replaced: move the whole
checkout - its history, staged changes and untracked files - out of the cache
(it names `~/.local/share/alter-agent/skills-kept/<pack>-<time>-<pid>`), then
run `./install.sh`, which clones a fresh copy at the pin. Take what you need
from the kept checkout; anything copied back into the cache counts as a local
change again.
The installer is not transactional: one that fails partway keeps the links it had
already set and reports the rest, so fix the cause and run it again. On a
FirstMate machine, firstmate-config's `./install.sh --rollback` undoes the link
changes made during its own runs.

**Upgrading from an earlier alter.** Earlier versions kept the pack cache in
`~/.local/share/alter/skills-src` and observations in `~/.local/state/alter`. The
installer hands each skill link it made there over to the new cache (same name,
same skill, once the new copy is at its pinned commit; the old link is put back
if relinking fails) and never reads, moves or deletes anything else in those
directories, which may belong to another tool. Earlier observations are not
moved; to keep counting them, copy them deliberately with
`bin/alter lesson import ~/.local/state/alter/observations` (only files shaped
like alter observations in real directories, never over or through an existing
entry; an interrupted import leaves no partial copy; delete a copy to undo it).

On a FirstMate machine you do not need to do any of this by hand:
firstmate-config's `install.sh` (and so `fm update`) clones this repository into
`ALTER_ROOT` (default `~/Developer/tools/alter`) when it is missing and runs this
installer, but only after it has checked that the checkout is clean, comes from
exactly this repository's `main`, and contains the alter revision
firstmate-config was reviewed against. That origin check is literal: a checkout
whose origin is `https://github.com/inkayat/alter` (no `.git`) or an SSH URL is
refused until you set it with
`git remote set-url origin https://github.com/inkayat/alter.git`. `fm update`
fast-forwards it together with FirstMate and firstmate-config (same guards:
clean, an upstream, no local-only commits); `bin/alter update` does the same for
alter alone. Running crewmates keep the skill they loaded; new tasks get the new
one.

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
mode shares, the report block, the learning trigger, the learned rules that bind
every task and a trigger index for the rest. A learned rule with a narrower
trigger lives in a topic file under
[references/learned](skills/alter/references/learned), which a task reads only
when the index row for that topic applies, so the core stays short as rules
accumulate.

## How alter improves itself

```
miss during a task ──► scripts/lesson note ──► local observation file (one per class, this machine)
                                                │ distinct task ids counted
                    2 distinct tasks, or 1 irreversible ──► "threshold: reached"
                                                │
Captain opens a learn task on this repo ──► one rule (SKILL.md §5 or a topic file it indexes) + evals/scenarios/L-nnn.json
                                            (generic rule, synthetic eval; the evidence stays local)
                                                │
                     PR ──► lesson gate labels it ──► lesson:pure-add  (one rule added or sharpened, with its eval)
                                                  └─► needs-human     (anything else, with the reasons)
                     a person reviews and merges; nothing merges itself, and no
                     orchestrator merges one on its own or under away authority
```

The design follows the self-improvement loop of
[senior-engineering-partner](https://github.com/bjgreenberg/senior-engineering-partner):
instances are counted on disk rather than remembered, two instances make a pattern,
an irreversible cost needs only one, every rule ships with an eval that would have
caught the original miss, one rule per PR, the loop may add or sharpen but never
relax, and a person approves every rule. `scripts/lesson_gate.py` only tells the
reviewer which kind of change it is; the gate always runs the base branch's copy
of it, so a PR cannot relabel itself by editing the classifier. The label is
advice: the workflow file itself comes from the PR, and a person decides.

A learn PR is public before anyone reviews it, so it carries only a generic rule,
a synthetic eval and non-identifying provenance (`local:<slug>`); the origin story
goes to the orchestrator, not into the repository. Publishing any real incident
detail needs the owner's explicit permission first
([learning-loop.md](skills/alter/references/learning-loop.md)).

**Observations stay on the machine.** Worker output can carry project names, paths
or customer data, and this repository is public, so the default store is a file
under `~/.local/state/alter-agent`. Evidence entries carry the task id and date,
not the host name. firstmate-config's `fm-retro-scan` records most of them
mechanically from FirstMate's fleet ledger, and keeps the Captain's own lessons
in a separate local namespace (`--repo local/captain`). The task wrapper always
records locally.

```sh
~/.agents/skills/alter/scripts/lesson list          # open observations (reuse a slug)
~/.agents/skills/alter/scripts/lesson note "<trigger>" --class <slug> --task <id> --evidence "<what, cost>" [--irreversible]
~/.agents/skills/alter/scripts/lesson show <slug>   # evidence and threshold, for a learn task
~/.agents/skills/alter/scripts/lesson next-id       # next free L-nnn
```

`--shared`, typed by a person on each call to `bin/alter`, counts across machines
as GitHub issues in this repository instead. There is no environment switch for
it, so an inherited variable can never publish; `ALTER_LESSON_LOCAL=1` and the task
wrapper refuse it. Only issues and comments by trusted accounts count
(`ALTER_LESSON_TRUSTED`, default the repository owner), so a stranger's comment can
neither add to a count nor reach a learn task; account provenance is not proof that
a person wrote the text. A failed GitHub call stops the command instead of reading
as an empty store. Use it only with a private repository or with evidence you are
willing to publish.

## One-time setup

1. **No repository setting needs to change.** Each workflow declares the
   permissions it uses (the lesson gate labels PRs; the observations workflow
   closes shared issues), so the repository default can stay read-only. Nothing
   merges itself; protecting `main` with a required review is optional.
2. **Register this repo as a FirstMate project** on each Captain machine, so a
   learn task has a project to run in and ships through FirstMate's normal
   direct-PR flow. Give it a name no other project on that machine uses (for
   example `alter-agent`); never rename, re-point or replace an existing project
   that happens to be called alter. Keep that project checkout separate from
   `ALTER_ROOT`, the checkout this machine runs.
3. **Optional live evals** on the home server's self-hosted runner: give the runner
   the label `alter-evals`, then set repository variables `ALTER_LIVE_EVALS=true` and
   `ALTER_EVAL_CMD` (for example `claude -p`). A pure-add lesson PR then also runs
   its own eval and the core evals, so you see the result before you merge.

## Layout and checks

| Path | What |
| --- | --- |
| `skills/alter/` | the core skill, mode references and learned-rule topic files (`references/learned/`) |
| `skills/qa-acceptance/` | live, screenshot-backed acceptance QA (moved from firstmate-config) |
| `skills/external.lock` | shared skills pinned by commit |
| `evals/` | scenario schema and scenarios (`core-*` for always-on rules, `L-nnn` per learned rule) |
| `scripts/check.py` | structural checks (CI and `alter check`) |
| `scripts/lesson_gate.py` | labels a PR as a pure add/sharpen lesson or not; merges nothing |
| `scripts/run-evals.py` | opt-in live evals (`ALTER_EVAL_CMD`) |
| `tests/` | offline tests: install/uninstall, lesson counting (local and fake gh), lesson gate, scoped rule topics |

```sh
python3 scripts/check.py && for t in tests/*.sh; do /bin/bash "$t" || break; done
```
