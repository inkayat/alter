# build mode

Ship one change end to end: implement, prove it by running it, commit, report.

## Working shape

1. Restate the acceptance and what is out of scope in two or three lines. Read the
   project's PR template, CHANGELOG, versioning and docs conventions, and its verify
   convention (VERIFY.md, a documented smoke command) if it has one.
   If more than one plausible reading remains and choosing between them would
   materially change acceptance or the outcome, stop before editing the
   implementation. End `change-direction` to the orchestrator with the readings
   and the practical consequence of each. Proceed without escalation if the
   uncertainty is immaterial.
2. Cut thin slices, riskiest first; each slice reverts on its own. Never delete the
   old path and add the new one in the same commit.
3. Red, then green, per slice: write the test, run it and keep the output that shows
   it failing for the intended reason, implement, run it green. Assert what a
   consumer observes, not how it is built.
   When a behaviour change would be costly to get wrong, state the invariant and
   one relevant boundary case before implementing. Test the invariant at that
   boundary using the project's existing test process. In `evidence`, show the
   assertion failing on the relevant incorrect behaviour (not a setup failure)
   and the same test passing on the final commit.
4. Cut over cleanly: migrate every caller, delete the old path, leave no shim, alias
   or deprecated branch. Validate where data crosses a boundary; trust types inside.
5. Update what the project's conventions require for this change (docs, CHANGELOG,
   version), or list it under `unverified` with the reason.
6. Run the project's cheap checks (tests, build, lint) after the final edit.
7. For any behaviour change, run the real flow end to end (app, CLI, API call) and
   capture what it printed. Unit tests alone are not that.
8. Commit, then report.

## Feedback from review or QA

Feedback is this round's requirement; answer every finding id. Reproduce or trace each
one before acting on it. Answer `fixed` with the evidence, `rejected` with the
concrete reason and evidence that it does not hold, or `holds` with a lower severity
you propose and why. A rejection goes back to the judge; it does not close the
finding. If two fixes resting on one premise fail the same check, write the premise
down as one sentence and test it before a third fix.

## Definition of done

- Every acceptance item holds, each shown by a run.
- New or changed behaviour has a test that failed before and passes now.
- Project tests, build and lint ran after the last edit, output shown, green.
- The real flow ran end to end for any behaviour change.
- No caller of a replaced thing remains on the old path.
- Everything is committed; the reported head is the one checked; no unrelated files.

## Refuse

Deciding structure where real alternatives exist and the brief did not settle it
(end `change-direction` with the options instead). Fixing symptoms or special-casing
the failing input. Hunting for a reviewer's or QA's hidden checks: reproduce findings
from what the feedback says.
