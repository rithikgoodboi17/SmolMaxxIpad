# Product architecture and implementation plan

## Product direction

SmolMax is an iPad-native local AI workspace with an optional browser interface hosted by the iPad. The iPad remains the inference host; Chrome and other browsers are clients on the same trusted network.

## Delivery stages

### Stage 1 — app and build foundation
- SwiftUI app shell, model import and local conversation persistence.
- XcodeGen-generated project and unsigned IPA GitHub Actions pipeline.
- Standard iPadOS sandbox; no private APIs or increased-memory entitlement.

### Stage 2 — inference
- Pin a llama.cpp revision and build its iOS ARM64 static libraries with Metal enabled.
- Integrate the current llama.cpp C API rather than legacy pre-1.0 calls.
- Load GGUF with mmap enabled and retain the model file in app-owned storage.
- Add context length, GPU offload, thread count, batch size and temperature controls.
- Show estimated model size, context/KV-cache estimate and live memory diagnostics.
- Handle memory warnings, cancellation, model unload and app backgrounding safely.

### Stage 3 — long-context and long-output strategy
- Stream generated tokens to the UI instead of accumulating an unbounded output string.
- Use chunked prompt prefill so a large prompt is processed in bounded batches.
- Keep conversation history as structured turns and build a bounded prompt window.
- Apply a configurable rolling context policy: preserve system instructions and recent turns, summarize older turns, and allow the user to pin important notes.
- Persist generated output incrementally so an interrupted long response can be recovered.
- Expose context usage and stop generation before the context limit is exceeded.

Note: splitting output into chunks does not itself reduce model memory. The major memory costs include weights/pages resident in memory, KV cache, compute buffers and Metal allocations. Chunked prefill reduces peak temporary pressure; context-window management and KV-cache sizing control the persistent context cost.

### Stage 4 — local browser server
- User must explicitly enable the server.
- Bind only to the local network interface, not the public internet.
- Generate a high-entropy session token and show a QR code plus address such as http://<ipad-lan-ip>:<port>.
- Require token authentication for every API request and WebSocket session.
- Provide a stop button, idle timeout and clear connected-client list.
- Do not expose model files or arbitrary filesystem paths.
- Explain that clients must be on the same LAN; remote access needs a separately configured VPN or secure tunnel.

### Stage 5 — multimodal tools
- Speech-to-text using supported on-device speech APIs with permission prompts.
- Text-to-speech and a hands-free conversation state machine.
- Camera capture and photo/file attachments with explicit user action.
- Vision-capable local model support where a compatible model and memory budget exist; otherwise offer a clearly labelled remote vision provider.
- Web research through a configurable search provider with source citations and clear network disclosure.
- Image generation through a configured local diffusion backend only if hardware/model requirements are met, or an optional remote provider.
- File creation/export through native document-generation modules (Markdown, PDF, DOCX, PPTX, images).

### Stage 6 — accounts and sync
- Local-only mode remains first-class and requires no account.
- Optional account sign-in backed by a real authentication and sync service.
- Encrypt data in transit and at rest; provide export and delete controls.
- Never place server credentials or API secrets in the IPA or public repository.

### Stage 7 — AltSource distribution
- Publish an AltStore-compatible source JSON after a release artifact exists.
- Use versioned release assets and checksums.
- The unsigned IPA still needs a compatible signing/install route; an AltSource cannot bypass iOS signing rules.
- Keep the source feed separate from development builds and only advertise tested releases.

## Product constraints

- iPad Air M2 has 8 GB unified memory. mmap is not a promise that a model of arbitrary size will run.
- iPadOS can terminate apps under memory pressure. Avoid private APIs and do not promise Jetsam immunity.
- A browser server and remote research/image services require network access and must be opt-in.
- The app cannot provide ChatGPT/Gemini-equivalent voice, web research or image generation from a local text-only GGUF model alone. Each capability needs its own model or service integration.
