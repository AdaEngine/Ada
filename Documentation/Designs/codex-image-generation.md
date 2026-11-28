# Codex OAuth image generation in Ada Studio and Sloppy

Status: proposed, pending human approval.

## Behavior

Add an image provider selector to the existing image-generation settings. The
user can choose **Follow agent**, **Codex**, or **OpenAI API**. Sloppy also
offers its existing **FAL** provider. Generation remains opt-in. Preserve the
configured provider, model, credentials, and enablement when loading older
project or Sloppy configuration files.

| Selection | Route |
| --- | --- |
| Follow agent | Resolve the provider of the current turn, including model overrides. Use Codex OAuth for an OpenAI Codex turn and the OpenAI Images API for an OpenAI API turn. With another or unknown agent provider, ask the user to choose an image provider explicitly. |
| Codex | Use the product's connected Codex OAuth account, independently of the chat provider. |
| OpenAI API | Use the existing image API key and Images API, independently of the chat provider. |
| FAL (Sloppy) | Use the existing FAL configuration and model. |

Show the effective route when the current turn is known. Show a direct sign-in
or key setup action when the required credential is absent. Never silently
switch to another account, provider, or billing route after an auth failure,
rate limit, unsupported option, or failed generation.

## Product integration

- **Ada Studio.** Store the provider in the existing project
  `ai.imageGeneration` configuration. Expose it in the Agent settings for an
  open project using the Studio theme and shared selection control. On mobile,
  use the existing Codex OAuth credential store and refresh callbacks. For
  desktop ACP, resolve a Codex turn from the trusted, selected agent profile and
  use an explicitly connected, host-owned Codex account. External MCP callers
  without a trusted agent identity can use an explicitly configured provider.
  Browser, cloud, and remote hosts resolve credentials at the execution host.
  An unavailable capability is reported in settings and by the tool.
- **Sloppy.** Extend the existing `Settings → Image Generation` provider
  control and configuration/status endpoint. Use the effective model provider
  from the runtime invocation, including session overrides and delegated turns.
  Core uses its existing Codex OAuth service and refresh behavior. A global
  settings page without turn context describes the Follow agent rule. API key
  and FAL credential controls remain available when their routes are selected.

Keep `editor.image.generate` and `images.generate` as the public tool entry
points. Feed completed image bytes into the existing asset and artifact
writers. Preserve destination checks, overwrite policy, timeouts, and
cancellation. The tools return the actual image format and dimensions when
available. Validate output before writing it. Partial previews are insufficient
to mark a generation complete. Use the credentials of the chosen account only
with the first-party HTTPS endpoint and never put them in project settings,
tool arguments, responses, or diagnostics.

## Codex transport and scope

The Codex route sends the `image_generation` tool through the existing Codex
Responses endpoint. Resolve a supported host model for the connected account
from the Codex catalog, favoring the active Codex turn model when supported.
Use `input_image` for reference edits. Surface unsupported parameters before
writing an asset. Keep the existing Images API endpoint for the API-key mode.
The separate public Sign in with ChatGPT preview does not support the hosted
image generation tool. The Codex endpoint is a compatibility dependency, so
the provider must report upstream capability and request failures clearly.

Live probes on 2026-11-28 used the local Sloppy service's saved Codex OAuth
account. `gpt-6.2-sol` returned completed `image_generation_call` items for
opaque PNG generation, transparent PNG generation, and editing a supplied
reference with a transparent background. ImageIO identified all three as
valid 1254 × 1254 PNGs, even though the request specified 1024 × 1024. The
historical Hermes `gpt-5.4` host model returned `model_not_found`. This verifies
the endpoint and account. Studio credential wiring and device behavior require
their own verification.

## Acceptance and documentation

- Verify routing for the three selections, existing FAL settings, sessions with
  a model override, and missing authentication. Cover config round trips and
  confirm that a Codex failure cannot trigger an API-key or FAL call.
- Exercise generation and reference editing through the normal product tools.
  Cover successful final SSE frames, failure, truncation, invalid image bytes,
  refresh, timeout and cancellation with deterministic responses. Verify a
  Codex-authenticated Studio project saves an asset and a Codex-authenticated
  Sloppy session saves and exposes an image artifact.
- Verify the provider selector with keyboard and pointer input in Studio and
  Sloppy, and with touch on the supported mobile Studio screen. Inspect long
  labels, narrow layouts, selected state, and the missing-credential action.
- Update `Editor/Documentation/MobileAgentTools.md`, with a discoverable link
  from `Editor/README.md` and the existing agent tools guide. Refresh the
  bundled documentation snapshot if the guide is indexed there. Update
  Sloppy's `docs/guides/models.md`, already linked in the sidebar. Both guides
  show selecting Follow agent, generating an image, and overriding the route
  to OpenAI API. Check navigation links, documentation rendering, and the
  example against the real tool invocation during product verification.
