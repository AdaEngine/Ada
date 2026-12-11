# Fix WGSL compilation on Apple worker stacks

AdaEngine routes synchronous SAGA shader validation and native-stage compilation to an OS thread with an 8 MiB stack when an Apple caller has a smaller stack. This covers host WESL validation, native render and compute stages, shader graph validation, and auxiliary shader stages. Calls on sufficiently large stacks stay inline. Platforms without Darwin keep the existing execution path.

The worker receives only compiler input and returns the original compiler result. Graphics-device work stays on its existing queue. The original task checks cancellation before and after the synchronous handoff. A parse already running on the worker runs to completion under SAGA's existing limits.
