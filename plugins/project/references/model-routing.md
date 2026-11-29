# Model routing

The single source for which model and effort a delegate gets. Every brief, plan and delegation
points here; none restates it.

## Model

- **Opus**: work that is loosely defined, complicated, risky or judgment-heavy, or that touches payments, auth,
  infosec, schema, or hooks and guards. Every Opus pick names its reason: in the brief's `Model:`
  line, and in the plan next to the workstream.
- **Sonnet**: all other coding, and mechanical work. The default.
- **Haiku**: lookups only. Mechanical work that is not a lookup goes to Sonnet.
- **Fable**: only when a human requests or approves it. Never plan or pick it on your own.

Pass the model explicitly to `start_session` or `Agent`.

## Effort

- Pass the effort where the tool takes it: `low`, `medium` or `high`.
- The lead runs at low effort. Planning-heavy turns go to `project-planner` (high effort), not to
  a raised lead effort.
