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
- GitHub Actions build, IPA validation, release publication, and AltStore feed update on the development branch.

## Important: what large-model streaming does and does not do yet

The Storage-backed Engine Lab is a file-format and I/O prototype. It can index tensor metadata and read tensor byte ranges without reading the entire weight file into a single Data object. The packed-tensor outer-slice API reads a requested equal contiguous byte slice along the final indexed dimension, in bounded chunks. This is a low-level I/O primitive only: it does not establish how a given GGUF architecture packs experts, identify router-selected expert IDs, dequantize tensor blocks, or execute the resulting weights.

It does **not** execute transformer layers, convert streamed quantized tensors into llama.cpp graph inputs, or feed those tensors into token generation. Chat still uses the regular llama.cpp model loader with mmap. Memory mapping is not the same as a deterministic AirLLM-style layer working set or Colibrì-style MoE expert pager. The expert cache only recognises individually named expert groups; common GGUF MoE layouts pack experts into larger tensors, and architecture-aware per-expert slicing and routing are not implemented.

Therefore, this version must not be described as capable of generating with 14B/32B models merely because it can inspect their GGUF headers or read parts of their files. No large-model end-to-end streaming inference is implemented or device-validated yet.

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
- Streaming layer execution, MoE expert paging, or multi-device inference.
- Sustained thermal performance or background server behavior.

The next engineering milestone is architecture-aware streamed tensor execution, followed by numerical correctness tests against a reference implementation and end-to-end iPad benchmarks.
