# macOS release installer signature verification results

- **Result**: verified

- The original code rejected the notarized Apple Silicon ZIP in `TestVerifyMacRelease`. Green and Refactor accepted the same archive with the same production extraction and validation path.
- `go vet ./...` and `go test -race -count=1 ./...` passed on macOS with the release archive fixture enabled. The Linux x86_64 and aarch64 CLI cross-builds passed.
- The Developer ID signed universal CLI fetched the ZIP and SHA-256 from GitHub Release `v1.2.0` and installed it at a clean destination. The installed bundle reported version `1.2.0`, build `20261230`, and passed Gatekeeper and stapled-ticket validation.
- Apple Notary Service accepted the universal installer. Its submission log matches the code-directory hashes of the local arm64 and x86_64 slices. The end-to-end installation ran on Apple Silicon.
