# SmolMaxxIpad repository instructions

This is a native SwiftUI iPadOS local-LLM app for an iPad Air M2 (8 GB unified memory), not a web wrapper or remote-control client. The app uses an Objective-C++ bridge to llama.cpp built for iOS ARM64 with Metal. The owner works from an iPad and Windows PC without a Mac, so CI must remain able to build and package the unsigned IPA.

## Non-negotiable project truths

- The chat runtime currently uses regular llama.cpp model loading with `LLAMA_LOAD_MODE_MMAP`. Do not describe this as AirLLM-style layer streaming.
- `Sources/StorageBackedWeights.swift` currently indexes SafeTensors and can stream bounded byte ranges; it also has an experimental LRU cache for separately named expert groups. It is not connected to transformer execution.
- `streamOuterDimensionSlice` is only an equal-contiguous-byte I/O primitive. It does not prove that a model stores experts along that dimension, respect quantization block boundaries, perform expert routing, dequantize tensors, or execute them.
- Common GGUF MoE files pack experts into larger tensors. Do not claim individual expert paging works until architecture-aware expert offsets, quantization-safe slicing, routing and execution are implemented.
- The Server screen is informational. Do not claim an authenticated LAN inference service, distributed multi-iPad inference or reliable always-on background hosting exists.
- CI compile/package success is not proof of installation, generation, low memory use or performance on an actual iPad.

## Engineering approach

1. Read `AGENTS.md` before modifying inference code. Audit the exact pinned llama.cpp source/version and its iOS/Metal backend before choosing an integration point.
2. Work toward a real, narrow end-to-end vertical slice: a supported small dense GGUF model, file-backed weights, actual llama/ggml graph execution, generated tokens, deterministic comparison against the existing non-streaming baseline, and measured resident-memory / I/O behavior.
3. Do not invent a layer loop around `llama_context`, free model tensors after load, or pass arbitrary raw buffers to Metal and call it streaming. Follow tensor lifetimes, backend buffer ownership, scheduler placement, quant block layout, KV cache and graph reuse through the real loader and decoder.
4. Prefer a minimal, maintainable extension of llama.cpp if its pinned architecture supports it. If not, present evidence and compare a bounded port of an existing engine rather than building a fake bridge. Keep architecture support explicit.
5. Add tests at the lowest useful layer and an end-to-end test where feasible. Keep CI green. A successful build is not an inference test.
6. Only after dense execution is correct should you implement one explicitly supported MoE architecture, including router math and quantization-aware expert selection/paging. Do not promise arbitrary MoE coverage.
7. Keep model catalogue compatibility honest. Download availability is not inference compatibility. Use measured memory budgets for weights, KV cache, activations, runtime and Metal buffers.

## Git and delivery rules

- Never push to, rewrite, or merge into `main`. Do all work on `foundation/ios-app-refresh` or a feature branch based on it; open a PR targeting `foundation/ios-app-refresh`.
- Make small, reviewable commits. Do not change the AltStore feed manually; the push workflow owns it.
- Run the repository tests and CI. Fix failures before claiming a milestone.
- Do not add secrets, tokens, credentials, user data or private keys.
- Do not remove features or redesign UI unless the task requires it.
- Do not mark the large-model goal complete until there is real execution evidence and the owner has tested the IPA on their iPad Air M2.
