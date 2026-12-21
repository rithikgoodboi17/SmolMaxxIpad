# SmolMaxx iPad

A native iPad-first local AI workspace for standard iPadOS sandboxing and unsigned IPA distribution.

## Current implementation status

- SwiftUI iPad interface and local chat-history persistence
- GGUF import into app-owned Documents/Models storage
- Native Objective-C++ llama.cpp integration pinned to v1.2.0
- GGUF model loading with mmap enabled
- iOS ARM64 llama.cpp build configured with Metal support
- Runtime controls for context size, GPU layers, temperature and output length
- Recent-turn prompt budgeting to reduce context overflow
- Incremental response streaming and model-loading UI state
- GitHub Actions build, IPA bundle validation, versioned GitHub releases and an AltStore source feed

**Not yet verified:** A successful CI build does not prove that a GGUF model loads or generates correctly on an iPad. The app still needs an actual-device test with representative models. Tokenizer-aware prompt budgeting, rolling summaries, and model-specific chat templates are not implemented. The thinking-mode setting remains a UI preference and does not currently change model reasoning.

## Install and update

1. Add this source to AltStore Classic:
   `https://raw.githubusercontent.com/rithikgoodboi17/SmolMaxxIpad/foundation/ios-app-refresh/altstore-source.json`
2. Open the source in AltStore and install SmolMaxxIpad.
3. Refresh the source to check for newer builds. New successful Actions builds publish a versioned GitHub release and update the feed automatically.

The IPA is unsigned. AltStore Classic must sign it during installation. The feed is hosted from the development branch until a release is approved for the main branch.

## Build

GitHub Actions builds on a macOS runner using XcodeGen and xcodebuild. It validates the app's executable metadata, packages the IPA, publishes a GitHub release, and updates the AltStore feed.

## Memory guidance for an 8 GB iPad

Start with a small quantized model (roughly 1.5B–3B parameters), a 2K context, and the Auto GPU setting (currently mapped to 8 GPU layers). If the app is terminated, model loading fails, or generation becomes unstable, try fewer GPU layers, a smaller model, or a shorter context. Larger models and larger contexts can exceed practical memory even when mmap is enabled.

mmap allows the operating system to page model weights from storage; it does not make the model working set, KV cache, temporary buffers, or Metal allocations free. iPadOS can terminate the app under memory pressure. This project does not request private APIs or an increased-memory entitlement.

## Planned modules

1. Exact tokenizer-aware context budgeting and rolling conversation summaries
2. Secure opt-in LAN browser server with authentication
3. Dictation, speech playback, and camera-assisted vision
4. Web research through a configurable search provider
5. Image generation through a configured local or remote provider
6. File export (PDF, Markdown, DOCX and PPTX)
7. Optional account sync, with local-only mode remaining available

Remote services such as web search, cloud image generation, and cross-device account sync will be opt-in and will not be represented as local inference.

## Security

A LAN server must be opt-in, show its reachable address, require an access token, and support stopping the listener. Never expose an unauthenticated model endpoint to the local network. Account sync requires a real backend; credentials must not be embedded in the app bundle.
