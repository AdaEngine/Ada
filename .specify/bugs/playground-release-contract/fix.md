# Repair release inputs

Keep the existing SwiftTerm revision and remove the repeated pin. Build the Windows Ada Studio product from this worktree and run its agent resource export through `Editor/scripts/export-web-agent-contract.py`. Check the generated snapshot through the exporter and the WebUI test suite before packaging.

The engine and browser's tool schemas remain authoritative. Ada Cloud compatibility with earlier clients is tested in the Cloud repository.
