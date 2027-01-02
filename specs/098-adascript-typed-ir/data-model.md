# Data model

A module has an ASCII prefix and ordered declarations. A function selection records declaration index, name, reason, arity and optional scalar operations. An operation is an ordered parameter reference, a 64-bit literal or a wrapping add, subtract or multiply over previous values. The last result is returned. Only the compiler derives operations from resolved symbols. Generated identifiers use compiler indices.

A block pairs validated processes for three immutable binaries. Each observation carries a workload, order, sample, elapsed time, verified result, and work count. A failed validation invalidates the run. Raw data and executable hashes remain available for independent checking.
