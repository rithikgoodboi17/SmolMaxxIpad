# llama.cpp v1.2.0 storage and paging audit

Audited against the exact `v1.2.0` tag fetched by `.github/workflows/build-ipa.yml` (the workflow builds this tag for iOS ARM64 with Metal).

## Current app integration

`Sources/LlamaEngine.mm` loads with `LLAMA_LOAD_MODE_MMAP`, calls `llama_model_load_from_file`, then creates a regular llama.cpp context. This remains ordinary llama.cpp inference. The Swift `StorageBackedWeightStore` is not connected to the model loader, ggml graph, backend scheduler or Metal buffers.

## What the pinned engine already provides

### mmap and lazy tensors

- `llama_model_params` has `load_mode` and `lazy_mode`. The default lazy mode is `LLAMA_LAZY_MODE_AUTO`; the app currently explicitly chooses `LLAMA_LOAD_MODE_MMAP`.
- `LLAMA_LAZY_MODE_ON` does **not** mean "make every transformer layer stream from disk". It only affects tensors that the model architecture's loader explicitly marks with `TENSOR_READ_LAZY`.
- The loader header says those tensors are read row-on-demand and require mmap. The loader's `lazy_read::add` builds a set of mapped-file ranges for those marked tensors. The other weights continue through the normal model weight allocation / loading path.
- In the pinned tag, the marked tensors are special per-layer token-embedding / PLE-style tables in a subset of model implementations (including the Gemma 4, DeepSeek 4.1, Qwen 4 Exp and HY-V4 Flash implementations). This is not generic dense transformer block streaming.
- Setting `LLAMA_LOAD_MODE_NONE` is not an alternative: the loader still runs `load_all_data` and copies model tensors into backend buffers. It is not a layer-at-a-time decoder.

Relevant source:
- `include/llama.h`: load and lazy mode enums, model/context parameter structs.
- `src/llama-model-loader.h`: `TENSOR_READ_LAZY` and `lazy_read`.
- `src/llama-model-loader.cpp`: `lazy_read::add`, `load_data_range`, `load_all_data`.
- `src/llama-model.cpp`: model tensor allocation, backend buffer creation and loading.
- `src/llama-mmap.cpp`: mapped file ranges, page advice and partial unmapping.

### Native MoE cache (promising for the Colibrì side)

The pinned v1.2.0 engine also has an experimental `llama_moe_cache` integrated into `llama_context`:

- `llama_context_params.moe_cache_size` sets the cache budget in bytes; `moe_cache_cpu_share` controls the fraction of cache misses computed from host weights. Both default to disabled / zero.
- The cache is architecture-aware: the graph supplies the selected expert IDs from the real model router, and the cache manages selected expert slots, a recency/frequency LRU, expert copies, scale tensors and graph execution. This is materially different from dividing a packed tensor into arbitrary byte slices.
- The cache is not a general 'put experts on Metal' switch. In v1.2.0 it groups only eligible MoE layers whose expert tensors are backed by CPU/host buffers and whose compute backend participates in the cache. A layer with no eligible host-backed expert tensors is not cached. The budget is divided among participating device/layer groups; a nonzero request can still result in zero cached layers or a warning that some layers have no slots. The engine logs actual cache groups, layer count, slot count, direct-I/O decisions and (when the context is destroyed) hit/miss/upload counters. The app installs a process-global llama.cpp log callback once, preserves stderr output, and captures a bounded 64 KiB tail for the Settings diagnostics view. Final hit/miss/upload totals generally appear only after the model context is destroyed; use the unload action before inspecting them. The log collector makes these messages visible but does not prove cache activation unless the expected initialization lines are present on the target device.
- The cache is optimized for decode/small ubatches. Large prompt-processing batches may still upload experts from host memory. On iOS, direct I/O is an F_NOCACHE path with a CPU staging buffer in unified memory, not a separate SSD-to-GPU DMA path.
- It requires a GPU/IGPU backend, does not support tensor parallelism, and only caches layers assigned to a participating device whose expert tensors are recognized as CPU/host weight tensors. Cache budget must be large enough for the model's active experts; some placements can refuse to run without a cache.
- Cold host experts normally come from mapped model-file pages. When the engine judges that the mapped experts cannot fit in available page cache, its reader can bypass the page cache using aligned file reads. On Apple platforms it uses `F_NOCACHE` and a ring of aligned staging slots, with a CPU buffer fallback for unified-memory devices without a dedicated host buffer type.
- Therefore this is a real native expert cache with an optional disk-read path, but not a promise that every MoE model / every iOS Metal placement is supported. Device validation is still mandatory.

Relevant source:
- `src/llama-moe-cache.h/.cpp`: cache graph API, cache planning and reader.
- `src/llama-context.cpp`: creates the cache when `moe_cache_size > 0`, or errors if the model requires one and none is configured.
- `include/llama.h`: public context cache parameters.
- `ggml/include/ggml-backend.h`: backend capabilities and scheduler semantics.

## Implementation decision in SmolMaxxIpad

When the user opts into a nonzero cache budget, the app now applies llama.cpp's same expert tensor buffer override pattern as its CLI -cmoe option (\\.ffn_(up|down|gate|gate_up)_(ch|)exps), assigning matching expert tensors to the CPU backend buffer before model loading. This is necessary for the native cache to see host-backed expert weights; merely setting llama_context_params.moe_cache_size is not enough to request that placement. The app then exposes an opt-in 128/256/512 MiB native MoE cache budget. It checks the loaded GGUF metadata for `general.architecture` plus `<architecture>.expert_count` and passes the budget only for MoE models. The cache miss CPU share remains zero. If cache context creation fails, it retries once with the cache disabled; if the model placement requires a cache, that second attempt may still fail and the error is reported.

The UI and model status describe this as an experimental cache budget request, not proof that a particular tensor/layer was cached. The setting is off by default. This is a narrow native llama.cpp integration toward the MoE paging goal; it does not implement AirLLM-style dense layer streaming and does not connect the separate Swift storage prototype to dense inference.

## Next engineering work

1. Validate this MoE cache path with a small redistributable MoE GGUF whose expert layout and metadata are known.
2. Test on an actual iPad Air M2: load/generate, log cache hit/miss and direct-I/O status, measure peak memory and tokens/s. CI compilation is not sufficient evidence.
3. Inspect whether compatible MoE models can keep all expert tensors host-backed while routing their expert matmuls through the Metal cache. Catalogue those compatibility constraints explicitly.
4. For dense AirLLM-style execution, prototype a separate loader/backend design that preserves ggml tensor lifetime and scheduler ownership. Do not free model weights that a graph still references; the current public llama.cpp loader does not expose a generic per-layer streaming hook.
5. Only after a specific dense vertical slice has correct baseline-equivalent logits and bounded memory should it be labelled as streamed inference.
