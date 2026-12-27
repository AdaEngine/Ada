# Evidence model

A case has an ID, family, English prompt and private expectations. A trial has a unique host, version, case and repetition, a starting environment, terminal status, build and revision, measurements and checks supported by evidence. An absent trial stays missing. An interrupted or unverified trial cannot pass. A control never enters the trial set.

One pair compares the same case, host and repetition on two builds with matching conditions. Only repetition one contributes to the primary totals. Two more complete pairs may confirm a change. Each human comparison records a participant identifier, case, host, presentation order, preference, reason, assistance and retries. Keep these records separate from machine results.
