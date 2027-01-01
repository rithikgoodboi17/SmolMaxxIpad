# SmolMaxxIpad — AI engineering handoff

Last audited: 2027-01-01. Repository: `rithikgoodboi17/SmolMaxxIpad`. Working branch: `foundation/ios-app-refresh`. Default branch `main` is protected by project policy and must not be changed or merged into without explicit owner approval after device testing.

## User's hardware and hard constraints

- iPad Air M2, 8 GB unified memory, iPadOS 27.4 (owner-reported).
- Non-jailbroken. No Mac. User develops primarily from iPad and a Windows 11 PC.
- Native SwiftUI app; local model computation must happen on the iPad, not just display a remote UI.
- Existing distribution workflow builds an unsigned IPA for AltStore Classic and updates the development-branch source feed.
- Agents must not assume the user can run Xcode or perform Mac-only steps.

## Product goal

Build a polished native local-LLM app with a large-model research direction:
- Regular small/medium GGUF chat on-device using llama.cpp/Metal.
- AirLLM-inspired bounded layer/weight streaming for supported dense models.
- Colibrì-inspired hot/warm/cold expert management for explicitly supported MoE models, including actual routing and quantization-aware expert selection.
- Clear catalogue metadata: architecture, quantization, file size, context, actual engine compatibility, estimated total memory, and a clear warning when a model cannot fit.
- Apple-quality SwiftUI interface; no Agents section.
- LAN server and multi-iPad distributed inference only after local inference is reliable; iPadOS background suspension must be respected.

The goal is not to claim that any arbitrarily large model will fit. All active tensors, KV cache, activations, tokenizer/runtime and Metal/backend allocations must be counted. A model with large dense/shared weights exceeding the full device budget is not made viable just by paging experts.

## Exact current architecture

- `Sources/LlamaEngine.mm`: Objective-C++ bridge to llama.cpp. Model setup currently sets `mp.load_mode = LLAMA_LOAD_MODE_MMAP`, then calls `llama_model_load_from_file`, creates the context and uses llama.cpp for tokenization, chat template handling and decode. This is regular mmap loading.
- `Sources/LlamaEngine.h`: Objective-C bridge API.
- `Sources/StorageBackedWeights.swift`: SafeTensors header/index and shard validation, file-backed bounded chunk reads, layer tensor walk, equal byte slice helper, and bounded LRU for separately named expert groups. Not currently wired into `LlamaEngine.mm` or a ggml graph.
- `Sources/GGUFModelIndex.swift`: header-only GGUF v2/v3 index, split shard handling, tensor descriptors, alignment and overlap validation.
- `Sources/ModelCatalog.swift`: curated models plus a live Hugging Face GGUF browser. Listing/downloading does not mean the current engine can run a model.
- `.github/workflows/build-ipa.yml`: builds llama.cpp v1.2.0 for iOS ARM64 with Metal, generates the Xcode project, builds an unsigned IPA, validates packaging, uploads artifact, publishes a versioned release and updates the AltStore feed on pushes to the main/development branches.
- `README.md`: intentionally documents these limitations. Keep it truthful.

## Confirmed latest baseline

- Code commit `718dd83b30dd370b68a9a49f3fde3153059db2bb`: SafeTensors regression harness compiles the real GGUF index + SafeTensors reader together.
- CI run #82: `https://github.com/rithikgoodboi17/SmolMaxxIpad/actions/runs/52919572859` — **success**. Parser fixtures, llama.cpp ARM64 Metal build, Xcode project generation, unsigned IPA build, IPA validation, artifact upload, release and AltStore feed update all succeeded.
- The workflow generated feed-only commit `935252f0341c00c404ac29f37b1776b3d020e16d` ("Update AltStore source to 1.0.82"). This is the current branch head at the time of this handoff.
- AltStore source URL: `https://raw.githubusercontent.com/rithikgoodboi17/SmolMaxxIpad/foundation/ios-app-refresh/altstore-source.json`.
- Release tag: `v1.0.82`.

## Critical technical direction

Do not blindly implement "load model, then free weights after load". That breaks tensor ownership and graph/backend references unless the model loader and execution engine are intentionally designed for it. Do not assume a Swift file reader can feed weights directly into an existing llama.cpp graph without handling ggml tensor lifetimes and backend buffer registration.

First inspect the *exact pinned llama.cpp v1.2.0* source used in CI, especially:
- model loader / tensor creation and placement;
- mmap and no-mmap load modes;
- backend buffers, host-pointer wrapping, Metal buffer ownership and scheduler placement;
- tensor quantization and block alignment;
- graph reuse during decode, KV cache and synchronization.

Compare the pinned implementation with current upstream only to identify candidate mechanisms; do not silently upgrade the engine version or copy APIs from upstream without checking compatibility. Determine whether demand-paged mmap or backend-supported lazy mapping can provide a safe first step, and whether that meets the product's *measured* working-set goal. Distinguish OS page-cache behavior from deterministic layer residency.

## Required work sequence

### Milestone 1 — engine feasibility and test harness
- Produce a source-based design note mapping the loader and graph lifecycle.
- Choose a single small dense GGUF model (e.g., a tested 0.5B–1B Instruct model) and one tokenizer/template.
- Build a reproducible small fixture or use a redistributable test model in CI only if its license/download reliability permits it.
- Establish baseline deterministic token/logit output with normal llama.cpp loading.
- Add tests for storage-to-ggml/backend handoff and bounded allocations; tests must execute production code rather than a duplicate mock.

### Milestone 2 — actual dense streaming vertical slice
- Implement a narrowly scoped, architecture-specific method that obtains real weights from storage and feeds them to the same execution graph safely, or document a concrete engine limitation and propose the alternative.
- Compare logits against the baseline within a stated numeric tolerance, not just text similarity.
- Instrument bytes read, cache residency, peak working-set estimate, KV/activation/backend allocations and time per token.
- Keep the regular llama.cpp loader as a fallback. Feature-gate the experimental loader by architecture/model manifest.
- The slice is not complete until there is a real generation test. CI may cover host behavior; actual iPad M2 tests must still be performed by the owner.

### Milestone 3 — one MoE architecture
- Pick one real model whose GGUF layout is inspected and documented.
- Implement the exact router and top-k selection, quantization-safe expert range extraction and cache accounting.
- Verify output against normal inference on a machine that can run a reference model. Never infer expert layout by dividing arbitrary bytes into equal slices.
- Add safe eviction, cancellation, concurrent request handling and metrics.

### Milestone 4 — app and device integration
- Expose accurate model compatibility/memory estimates in the catalogue and prevent unsupported models from being presented as runnable.
- Test import/download/load/generate/chat persistence on the iPad Air M2.
- Profile thermal throttling and memory pressure. Tune context and GPU offload based on measured data.
- Only after stable local inference, implement LAN server/distribution work with authentication and lifecycle controls.

## Acceptance rules

- No claims such as "supports Kimi K2", "runs hundreds of billions of parameters", "AirLLM/Colibrì implemented", or "unlimited model size" without exact supported architecture, model, quantization and measured iPad evidence.
- A build-only CI badge is not proof of model inference.
- Keep `main` untouched. PRs must target `foundation/ios-app-refresh`.
- CI must run for pull requests, but PR validation must not publish a release or update the AltStore feed.
- Update this file and README whenever implementation status changes.
- Provide concise run/build/install steps for a beginner; no repeated questions for information already in this file.
