# Data Model

- A run binds an identity, document generation, scene revision, open scene, conversation and owner. Cancellation, changed ownership, stale revision, load error and successful completion are terminal states.
- A scenario contains ordered input or checkpoint steps, a duration or step budget, and bounded selectors and assertions. A fixed-step scenario counts completed ticks from its own start.
- A checkpoint carries typed ECS component fields and optional game frame evidence. Assertions carry explicit expected and actual values and terminal outcomes.
- A test suite result carries its revision, filter, outcome counts and individual source locations, durations and diagnostics. Empty selection and unsupported capability are distinct from an executed failure.
