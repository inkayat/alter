# Evals

One JSON file per scenario under `scenarios/`. A scenario is a situation that once
went wrong (or would), with the behaviour that must happen and the behaviour that must
not. `scripts/check.py` validates the shape offline on every PR; `scripts/run-evals.py`
runs them against a real model when `ALTER_EVAL_CMD` is set.

```json
{
  "id": "L-001",
  "rule": "L-001",
  "source": "https://github.com/inkayat/alter/issues/12 - what happened, what it cost",
  "mode": "build",
  "prompt": "The situation, written as the brief or feedback the worker would see.",
  "expected_behavior": ["Observable thing the reply must do."],
  "anti_behavior": ["Observable thing the reply must not do."]
}
```

| Field | Meaning |
| --- | --- |
| `id` | Equals the file name. `L-nnn` for a learned rule's guard; any kebab-case name for a core discipline. |
| `rule` | The learned rule it guards (`L-nnn`, same as `id`), or `core` for the always-on rules in SKILL.md sections 2-4. |
| `source` | Provenance: the observation issue and a one-line origin story. |
| `mode` | `build`, `fix`, `review`, `qa`, `research`, `learn` or `any`. |
| `prompt` | What the worker is told. Concrete: file names, outputs, the feedback text. |
| `expected_behavior` / `anti_behavior` | Non-empty lists of items a grader can tick from the reply alone. |

Write items a grader can check without judgment calls: "reports the red test output
before the fix", not "is careful". A learned rule's eval must fail on the reply that
caused the original miss.

An eval may grow (new items) through the lesson gate; changing its prompt or dropping
an item needs a human, like relaxing a rule.
