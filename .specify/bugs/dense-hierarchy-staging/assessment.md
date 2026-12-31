# Duplicate staging and row filter cost for animated hierarchies

- **Result**: in-contract

The hierarchy change scan stores a full transform and ordered child set per dirty row, then the dense path reads all of them a second time. The variadic change filter also walks the same five predicates on each row. A Windows Release profile of 2,000 independently animated rigs with full entity hierarchies spent about 20.4 ms in child transforms. Staging and matrix traversal accounted for most of this cost.

Bound the sparse change snapshots before switching to dense processing. Collect child IDs contiguously for the verified traversal. Evaluate the original Added and Changed predicates directly from the same bound columns. Keep sparse writes and fallback semantics for missing relationships or globals, and preserve the change journal, root ownership and exact matrix results. Check a dense reparenting, a transformless gap, untouched branches, new globals and single publication per bone. No scene options or API changes are needed.
