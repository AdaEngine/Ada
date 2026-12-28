# Data Model

| Entity | Field | Invariant |
|---|---|---|
| StoreRelease | version | Public release and native manifest use 1.0.0. The Git tag is native-v1.0.0. |
| NativePackage | SDK dependency | Only the Steamworks package declares the fixed Valve DLL. The public ZIP omits it. |
| LocalApproval | fingerprint | Project identity, archive files and exact resolved SDK bytes determine approval. |
| GamePayload | files | The staged inventory covers the adapter, metadata and resolved Valve DLL. |
| SteamSession | request | One store is in flight. A result for the expected App ID settles that store. |
