# Learned rules: writing tests

Read on the trigger `SKILL.md` section 5 gives for this file. Each rule binds in
every mode whenever its own trigger applies.

<!-- learned-rules: appended by the learning loop, one rule per PR -->

- **L-001** (eval `L-001`): When authoring tests meant to use original inputs, compare each input with published examples before starting expensive verification. Replace accidental matches with distinct inputs that preserve coverage, and document why any intentional match is needed, such as for boundary or compatibility coverage.
