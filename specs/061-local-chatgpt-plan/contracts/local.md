# Loopback API

On the authenticated local launcher, GET /v1/ai/studio-config advertises the plan. GET /v1/ai/providers combines catalogs. Under /v1/ai/chatgpt-plan use GET for owner status, DELETE to revoke, POST /attempts to start, GET /authorize for one-use popup launch, GET and DELETE /attempts/{id} to poll and cancel, and POST to confirm after callback. POST /generate requires account, connection, provider, mode, operation, listed model, history and tools. Emit normalized text, tool, usage and complete events or a safe failure. Keep credentials inside the local edge.
