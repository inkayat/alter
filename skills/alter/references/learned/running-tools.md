# Learned rules: running tools

Read on the trigger `SKILL.md` section 5 gives for this file. Each rule binds in
every mode whenever its own trigger applies.

<!-- learned-rules: appended by the learning loop, one rule per PR -->

- **L-002** (eval `L-002`): Before invoking a third-party compiler, build tool, or test runner, check where it and its subprocesses write temporary files, caches, and working-directory artifacts. Redirect those incidental writes to task-owned scratch space using supported flags, environment variables, or a scratch working directory as needed; use another check if a known write would still fall outside the task's allowed write area.
