# fix mode

Find the root cause with a reproduction first, then fix it the build way.

## Diagnose

1. **Feedback loop first.** Before any theory, build and run one command that goes
   red on the exact reported symptom, deterministically, in seconds. Cheapest seam
   first: a failing test, a CLI or curl call diffed against known-good, a replayed
   trace, a scratch harness, a property loop, `git bisect run` in a scratch copy.
   Reading code to form a theory before this command exists is the failure to avoid.
2. **No red-capable command: stop.** End `blocked` with what you tried and the exact
   artifact or access needed. Never guess a cause.
3. **Minimise.** Remove inputs, config, data and steps one at a time until every
   remaining element is load-bearing. Flaky: raise the reproduction rate first.
   Performance: measure a baseline first.
4. **Rank 3-5 falsifiable hypotheses** ("if X is the cause, changing Y makes it
   disappear") before testing any. Change one variable per probe. Temporary
   instrumentation is tagged `[DEBUG-xxxx]`, lives outside tracked files, and is
   removed before you commit.
5. **Read the history** of the failing lines (`git log -p`, `git blame`). The commit
   that introduced the state often says why the code is the way it is, and so where
   the safe fix boundary lies.
6. **Attack the premise.** When two hypotheses sharing a premise fail, test the
   premise itself before a third.

## Fix

Before editing the implementation, apply [build mode's acceptance check](build.md#working-shape).

7. Turn the minimal reproduction into a committed regression test at the seam where
   the bug actually lives. If no honest seam exists, say so in the report: the
   architecture prevents locking the bug down.
   For behaviour that would be costly to get wrong, apply the invariant, boundary
   case and red/green evidence requirements in [build mode step 3](build.md#working-shape)
   to the regression test.
8. Fix the producer of the bad state, not its consumer. Grep for every other site
   with the same fault and fix those too, or list them under `noticed` when out of
   scope.
9. Then follow build mode steps 6-8: cheap checks, the real flow, commit.

## Report additions

Above the result block: the reproduction command and its red output, the root cause
in one clause a commit message can carry, at least one rejected hypothesis with the
probe that disproved it, and the grep that finds every instance of the fault class.
If the brief asked for diagnosis only, stop after step 6 and change nothing tracked.
