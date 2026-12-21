# SmolMaxx iPad

A native iPad-first local AI workspace for standard iPadOS sandboxing and unsigned IPA distribution.

## Current implementation status

- SwiftUI interface and local chat-history persistence
- GGUF import into app-owned Documents/Models storage
- Native Objective-C++ llama.cpp integration pinned to v1.2.0
- GGUF model loading with mmap enabled and iOS ARM64 Metal build
- Runtime controls for context size, GPU layers, temperature and output length
- Incremental response streaming and prompt budgeting
- In-app model catalogue with direct GGUF downloads from Hugging Face, search and installed-model management
- Customizable theme, accent colour, chat density and text size
- Extended-memory diagnostic accurately reports that this build does not request Apple's increased-memory entitlement
- GitHub Actions builds unsigned IPAs, validates executable metadata, publishes releases and updates the AltStore source feed

**Not yet verified:** CI compilation does not prove real model inference. Test downloading, loading and generating on an iPad. Model-specific chat templates and tokenizer-aware context budgeting are not yet implemented. Rolling summaries and functional thinking modes are not implemented. The auto-load preference is currently saved but not wired to launch behavior.

## Install and update

Add this source to AltStore Classic:
`https://raw.githubusercontent.com/rithikgoodboi17/SmolMaxxIpad/foundation/ios-app-refresh/altstore-source.json`

Install SmolMaxxIpad from the source, then refresh the source to check for newer GitHub releases. The IPA is unsigned and AltStore must sign it. The source is hosted on the development branch pending approval to merge to main.

## Model catalogue

The catalogue currently offers Qwen 2.5 0.5B, Llama 3.2 1B, Qwen 2.5 1.5B, SmolLM2 1.7B and Qwen 2.5 3B in Q4_K_M GGUF variants. Downloads are fetched directly from their Hugging Face repositories.

For an 8 GB iPad, begin with Qwen 2.5 1.5B Q4_K_M or Llama 3.2 1B Q4_K_M at 2K context. The 3B option is more demanding and may require reducing context/GPU layers. Leave extra free storage beyond the model file size.

## Memory entitlement

This app does not request Apple's increased-memory entitlement. iPadOS does not expose a supported public runtime API for an app to query that entitlement from inside itself. The settings diagnostic therefore reports the app's known build configuration and physical device memory; it does not mislabel available RAM as entitlement status. AltStore cannot grant Apple's entitlement.

## Planned modules

Secure opt-in LAN server, dictation and speech, camera vision, web research with citations, image generation, document export and optional account sync remain planned. Remote services will be opt-in and will not be described as local inference.
