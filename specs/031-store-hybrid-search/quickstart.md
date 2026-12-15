# Validation quickstart

Use a disposable Store profile and the existing Store HTTP harness with local Postgres 17, Redis, Pillow, and built AssetStore, Identity and Catalog executables. Never use live catalog state for mutation checks.

1. Run the focused HTTP route before and after the implementation. Assert eligibility, strong and weak lexical matches, verified-only filtering, update/removal and disabled-vector fallback.
2. Repeat against a pinned vector-capable database and a private model. Disable, stall and restart inference. Interleave edits, account deletion, repeated jobs, backfill, and a model promotion. Check the active revision and Store behavior after each commit.
3. Run the same labeled role queries against legacy, text-only, vector-only and hybrid profiles. Report by language, including missing roles, evidence claims, and top-three coverage. Record deadlines, queue age and representative resource use.
4. Ask desktop Ada AI and an MCP client for a space platformer in English and Russian; inspect tool calls, results and compatibility evidence. Verify negotiated legacy behavior and no writes. Run installed Windows/macOS checks and the offline guide generator and freshness verification.

From the `ada_cloud` checkout, the disposable HTTP harness is the production-route
entry point for native verification:

```sh
python3 scripts/test_store_http.py --binary /path/to/AssetStore \
    --identity-binary /path/to/Identity --catalog-binary /path/to/Catalog
```

Append `--verify-vector-lifecycle` to exercise pgvector with controlled inference,
including a two-process replay, timeout and atomic model promotion. Append
`--evaluate-search` with `STORE_EMBEDDING_URL` and
`STORE_EMBEDDING_REVISION` set to the private E5 runner to produce comparative
JSON results. The test runner accepts `STORE_TEST_PG_BIN`,
`STORE_TEST_REDIS_BIN`, and `STORE_TEST_PG_LOCALE`.
