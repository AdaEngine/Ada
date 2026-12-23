# Local ChatGPT plan implementation

## Scope and design

Apply the approved spec and preview 1. Extend the Python loopback launcher, React WebUI and shared translations. No Cloud deployment, Swift behavior, new backend service or CLI credentials. The local development stack runs on POSIX including Ubuntu on WSL. Use PyJWT with cryptography for signed OpenID tokens. Keep provider requests bounded and do not follow redirects.

## Delivery

1. FR-001, FR-002, FR-003, FR-006. Register a local plan handler before Cloud proxying. Verify Identity on every request. Use a five-minute per-session attempt, callback on a free loopback port, one-time launch, token validation, explicit completion, generation checks and protected atomic storage. Serialize renewals, isolate owners and revoke on disconnect.
2. FR-004, FR-005. Combine catalogs at the authenticated boundary. Adapt editor history, tool calls, results and images to streamed Responses. Preserve user approval and Undo. Keep host and billing sources separate.
3. FR-002 to FR-007. Reuse the settings modal, picker and composer, including a cancellable popup, stale-result rejection, localized recovery, explicit selection and usage link. Preserve hosted contracts.
4. Exercise each slice via Red, Green and Refactor in WebUI scripts and Node tests. Run real HTTP fixtures, browser renders, Windows to WSL, localization, build and contribution checks. Document live account limitations separately.
5. Update StudioWebDevelopment.md and StudioWeb.md under Sources/AdaEngine/AdaEngine.docc/Articles/Studio, check AdaEngine.md Topics, regenerate and verify offline guides and walk through the cube and Undo example. Converge, review independently and verify the evidence.

The constitution is satisfied by explicit design approval, scoped changes, tests before behavior and separate review. See [contracts](contracts/local.md), [data](data-model.md), [research](research.md) and [verification](quickstart.md).
