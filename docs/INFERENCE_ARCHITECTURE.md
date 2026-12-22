# SmolMaxx storage-backed inference research

## Goal

Make SmolMaxx useful on memory-constrained iPads by investigating model execution where all model weights do not need to be resident in fast memory at once. This is not the same as adding a large GGUF download link.

## Reference designs

### AirLLM-style layer streaming

AirLLM preprocesses supported checkpoints into layer-oriented files, then streams the current layer into accelerator memory and prefetches the next one. It reduces peak accelerator weight residency, but requires the complete checkpoint on storage, sufficient host memory for execution state and a model implementation compatible with its framework. It is a Python/PyTorch/Transformers system, not an iOS library that can be linked into this app.

### Colibrì-style expert paging

Colibrì targets sparse mixture-of-experts (MoE) architectures. Dense/shared weights remain resident, while routed experts are fetched from storage and cached according to use. This is different from layer streaming: a token may activate only a subset of a very large expert pool. The desktop engine's OS, storage, kernel and accelerator paths are not directly portable to iPadOS.

## iPad constraints

- The iPad Air M2 has 8 GB of unified physical memory shared by CPU, GPU, OS and apps.
- iPadOS controls app memory termination; the app cannot promise a fixed usable RAM allowance or bypass Jetsam.
- File-backed mapping is not proof that the entire model can be executed safely. The OS may page mapped data in under pressure.
- Each token may require repeated reads of many layers. Storage bandwidth, random I/O, prefetch accuracy and thermal throttling may dominate latency.
- KV cache, activations, temporary compute buffers, tokenizer state and UI memory remain resident even when weights are streamed.
- MoE paging is only viable if the architecture is supported and the dense/shared portion plus active experts and cache fit the practical memory budget.

## Proposed implementation sequence

1. Correct chat semantics: use the model's GGUF tokenizer.chat_template through llama.cpp, preserve system/user/assistant roles, and reject unsupported templates with an actionable error. Do not synthesize generic Human/Assistant prompts.
2. Measure the current baseline: benchmark model load peak memory, prompt prefill, decode tokens/sec, storage reads, context/KV use, thermal behavior and memory-warning response for 0.5B–3B models.
3. GGUF storage inspection: map tensor names, tensor offsets, layer boundaries, quantization types and alignment. Validate split GGUF handling and model metadata before attempting selective loading.
4. Bounded layer residency prototype: design a native backend that loads a single layer (or a small window) from app-owned model storage, schedules Metal work, releases layer buffers deterministically and prefetches the next layer. Keep the ordinary llama.cpp path as a known-good fallback.
5. MoE expert cache prototype: only after a supported MoE architecture is identified, keep dense/shared weights and a bounded expert cache resident, page expert tensors by file offset, and measure cache hit/miss and random-read costs.
6. Device validation: test on the actual iPad with memory pressure, screen lock/background, cancellation, low storage, and long contexts. Publish only models that complete an end-to-end prompt/reply test.

## Non-goals and honest claims

- Do not claim 70B or 100B+ local support from a catalogue entry or from successful file download.
- Do not equate GPU offload layers with AirLLM layer streaming.
- Do not claim memory mapping alone provides a bounded resident set.
- Do not port desktop CUDA/Vulkan assumptions to iPadOS.
- Do not claim Colibrì compatibility until its model families, file format, and required runtime components have been ported and tested.

A realistic first milestone is correct model-native chat plus reliable 1B–3B inference. A later experimental layer-streaming prototype can test whether larger dense models are usable at very low speed. Sparse MoE expert paging is a separate, more ambitious research milestone.
