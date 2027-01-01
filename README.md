# SmolMaxx iPad

A native SwiftUI local-AI workspace for iPadOS. The development branch is experimental; CI builds an unsigned IPA, but real inference and streaming performance must be verified on an iPad.

## Implemented

- SwiftUI iPad interface with native system typography, light/dark/system appearance, native materials, and Liquid Glass effects on supported iPadOS versions.
- Local chat history and incremental response display.
- GGUF import/download, model selection, and llama.cpp inference with the model's embedded chat template.
- llama.cpp v1.2.0 built for iOS ARM64 with Metal; model loading currently uses llama.cpp's mmap mode.
- Context, GPU-layer, temperature, and output-token controls.
- On-device token-speed measurement for a loaded model.
- Experimental Storage-backed Engine Lab under **Models**:
  - Header-only SafeTensors index support, including sharded checkpoints.
  - Header-only GGUF v2/v3 tensor descriptor index, including split GGUF files.
  - Bounded file reads in chunks (default 4 MiB), plus bounded byte-range reads.
  - Equal contiguous outer-dimension slice reads for packed tensors when the tensor layout satisfies the API's divisibility assumptions.
  - A bounded LRU cache for separately named expert tensor groups.
  - Basic storage throughput and cache inspection.
- **Experimental native llama.cpp MoE expert cache option** (off by default): the app detects GGUF architecture expert-count metadata and can request a 128/256/512 MiB cache budget from llama.cpp v1.2.0. The cache uses the model's real router-selected expert IDs and ggml/Metal graph integration; compatibility depends on expert tensor placement, model architecture, backend support and an adequate cache budget.
- GitHub Actions build, IPA validation, release publication, and AltStore feed update on the development branch.

## Important: what large-model streaming does and does not do yet

There are now **two separate experimental storage/paging paths**, and neither should be confused with general large-model support:

### Native llama.cpp MoE expert cache

The chat runtime now exposes an opt-in cache budget for supported Mixture-of-Experts (MoE) GGUF models. This uses llama.cpp v1.2.0's own architecture-aware `llama_moe_cache`: the model graph provides the router-selected expert IDs, and llama.cpp manages expert slots, recency/frequency eviction, expert copies and backend graph execution. Where the engine's host-memory and platform conditions permit, its reader can fetch cold host-backed experts from the mapped model files using an Apple `F_NOCACHE` read path.

This is **not guaranteed for every MoE model or every Metal placement**. The cache requires a supported GPU/IGPU backend, does not support tensor parallelism, only caches layers with compatible host-backed expert tensors and must be large enough for the model's active experts. The app requests 128, 256 or 512 MiB (or Off); an initialization failure triggers a retry without the cache, but models that require a cache can still fail. The displayed budget is a request, not proof that every layer was cached. No MoE model has yet been validated end-to-end on the target iPad in this project.

The native cache does **not** eliminate the memory needed for dense/shared weights, KV cache, activations, tokenizer/runtime state or Metal buffers. It cannot make an arbitrarily large dense base component fit in 8 GB.

### Storage-backed Engine Lab

The Swift Storage-backed Engine Lab remains a separate file-format and I/O prototype. It indexes tensor metadata and reads tensor byte ranges in bounded chunks. Its packed-tensor outer-slice API reads an equal contiguous byte slice along the final indexed dimension; it does not prove that a particular model stores experts along that dimension, handle quantization block boundaries, identify router-selected experts or execute the resulting weights. Its Swift LRU only recognises separately named expert tensor groups.

### Dense model streaming

The chat engine still uses the normal llama.cpp model loader with mmap for ordinary model weights. It does **not** execute transformer layers from a deterministic AirLLM-style layer working set, and the Swift storage reader is not wired into dense llama.cpp graph execution. mmap and OS page caching are not the same as a model-aware layer streamer.

Do not describe this version as generating with 14B/32B models merely because their GGUF headers can be inspected or file ranges can be read. Download availability is not inference compatibility. There is no end-to-end dense layer-streaming test or device-validated large-model inference yet.

A source-level audit of the pinned llama.cpp implementation is in [docs/LLAMA_CPP_V1_2_0_STORAGE_AUDIT.md](docs/LLAMA_CPP_V1_2_0_STORAGE_AUDIT.md).

## Model catalogue

The app now includes a curated built-in catalogue plus live Hugging Face GGUF repository search, paged in batches of 100. The browser lists available single-file GGUF variants and publisher-reported file sizes. Downloads check available storage when file-size metadata is present and verify the downloaded byte count before installing. Split GGUF download sets are deliberately disabled because the app does not yet download and validate all shards as one atomic model. The current chat engine's ability to load a model depends on its architecture support, quantization support, context/KV cache, Metal allocations, and available memory. A model's file size alone does not determine its runtime memory.

Community entries may be downloaded for experimentation, but downloading does not imply the current chat engine can load or generate with them. Check the model card, license, architecture, quantization and file size before downloading. Begin with a small instruct model and a short context window while validating the device build.

## Server and multi-device status

The Server screen is informational only. An authenticated LAN inference endpoint, browser UI, multi-device layer/expert sharding, and reliable background hosting are not implemented. iPadOS can suspend apps, so an unrestricted always-on server cannot be promised. Multi-device inference would require an explicit distributed execution protocol; devices do not automatically pool their RAM.

## Install and update

Add this source to AltStore Classic:

`https://raw.githubusercontent.com/rithikgoodboi17/SmolMaxxIpad/foundation/ios-app-refresh/altstore-source.json`

Refresh the source to check for releases. The IPA is unsigned and must be signed by AltStore. This source follows the development branch; `main` remains separate pending explicit approval.

## Validation

CI success verifies that the project compiles and the IPA packages. It does not validate:
- Installation or launch on the user's iPad.
- Model downloads, model loading, or actual token generation on-device.
- Cache activation, cache coverage, cache-hit behavior, cold-expert read behavior, token generation and peak memory on a compatible MoE GGUF.
- Dense AirLLM-style layer-streamed execution or multi-device inference.
- Sustained thermal performance or background server behavior.

The next engineering milestone is architecture-aware streamed tensor execution, followed by numerical correctness tests against a reference implementation and end-to-end iPad benchmarks.


## Reading MoE cache diagnostics

Open Settings → llama.cpp runtime diagnostics to inspect the captured llama.cpp log tail. Look for cache initialization lines reporting participating layers, slots, and direct-I/O decisions. After generation, use **Unload model & finalize cache statistics**; llama.cpp normally prints hit, miss and upload totals during context destruction. The collector is bounded to the latest 64 KiB, so very long logs can be truncated. If no cache initialization lines appear, do not infer that the requested budget was used. These logs still need to be checked on the target iPad with a known-compatible MoE model.



When the experimental MoE cache is enabled, the loader also applies llama.cpp's CPU expert tensor buffer override (the same placement pattern as CLI -cmoe) before model loading. This is required for host-backed experts to be eligible for the native device cache. It remains model/placement dependent and requires real iPad validation.
