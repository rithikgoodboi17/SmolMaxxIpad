# SmolMaxx iPad

A native iPad-first local AI workspace, designed for standard iPadOS sandboxing and LiveContainer-compatible unsigned IPA distribution.

## Current foundation build

- SwiftUI iPad interface shell
- Local GGUF file import into app-owned storage
- Local chat history persistence
- Model configuration UI scaffolding
- GitHub Actions unsigned IPA packaging

**Important:** this foundation build does not yet contain a working llama.cpp inference engine. The legacy Objective-C++ wrapper used obsolete llama.cpp APIs and is intentionally excluded from this first clean Xcode build. Do not treat model import or the chat screen as proof that inference is working.

## Build

GitHub Actions uses a macOS runner, XcodeGen and xcodebuild. Run **Build unsigned iPad IPA** from Actions or push to a supported branch. Download the `SmolMaxxIpad-unsigned-ipa` artifact.

## Memory-mapping reality

The planned inference backend will use llama.cpp GGUF loading with mmap enabled. mmap lets the OS page model weights from the app's file storage on demand; it does not make the model's working set, KV cache, temporary buffers or Metal allocations free. iPadOS may still terminate an app under memory pressure. No private API or increased-memory entitlement is required by this project.

## Planned modules

1. llama.cpp iOS ARM64 + Metal backend, version-pinned and tested
2. Context/GPU-layer controls and memory diagnostics
3. LAN browser server with explicit opt-in, authentication and local-network permission
4. Dictation, speech playback and camera-assisted vision
5. Web research through a configurable search provider
6. Image generation through a configured local or remote provider
7. File export (PDF, Markdown, DOCX and PPTX)
8. Optional account sync, with local-only mode remaining available
9. AltSource JSON feed and signed/unsigned distribution notes

Features that require remote services (web search, cloud image generation, cross-device account sync) will be opt-in and will not be represented as local inference.

## Security

A LAN server must be opt-in, display its reachable address, require an access token, and support stopping the listener. Never expose a no-auth model endpoint to the local network. Account sync will require a backend and should not store credentials in the app bundle.
