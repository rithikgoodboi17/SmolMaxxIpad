#import "LlamaEngine.h"
#include "llama.h"
#include <atomic>
#include <string>
#include <vector>
#include <cstdlib>
#include <cstdio>
#include <cstring>
#include <mutex>



static std::mutex smol_log_mutex;
static std::string smol_log_buffer;
static constexpr size_t SMOL_LOG_LIMIT = 64 * 1024;

static void smol_llama_log(enum ggml_log_level, const char * text, void *) {
    if (!text) return;
    fputs(text, stderr);
    std::lock_guard<std::mutex> lock(smol_log_mutex);
    const size_t length = strlen(text);
    if (length >= SMOL_LOG_LIMIT) {
        smol_log_buffer.assign(text + length - SMOL_LOG_LIMIT, SMOL_LOG_LIMIT);
        return;
    }
    if (smol_log_buffer.size() + length > SMOL_LOG_LIMIT) {
        smol_log_buffer.erase(0, smol_log_buffer.size() + length - SMOL_LOG_LIMIT);
    }
    smol_log_buffer.append(text, length);
}

static void smol_clear_runtime_logs() {
    std::lock_guard<std::mutex> lock(smol_log_mutex);
    smol_log_buffer.clear();
}

static NSString * smol_runtime_logs_snapshot() {
    std::lock_guard<std::mutex> lock(smol_log_mutex);
    return [[NSString alloc] initWithBytes:smol_log_buffer.data()
                                    length:smol_log_buffer.size()
                                  encoding:NSUTF8StringEncoding] ?: @"";
}

static bool smol_model_has_moe_experts(const llama_model *model) {
    if (!model) return false;
    char architecture[128] = {};
    if (llama_model_meta_val_str(model, "general.architecture", architecture, sizeof(architecture)) <= 0) {
        return false;
    }
    const std::string expertCountKey = std::string(architecture) + ".expert_count";
    char expertCountText[64] = {};
    if (llama_model_meta_val_str(model, expertCountKey.c_str(), expertCountText, sizeof(expertCountText)) <= 0) {
        return false;
    }
    char *end = nullptr;
    const long long expertCount = std::strtoll(expertCountText, &end, 10);
    return end != expertCountText && expertCount > 0;
}

@implementation LlamaEngine {
    llama_model *_model;
    llama_context *_context;
    llama_sampler *_sampler;
    std::atomic<bool> _cancelled;
    NSString *_description;
}
- (instancetype)init {
    if ((self = [super init])) {
        _model = nullptr; _context = nullptr; _sampler = nullptr;
        _cancelled.store(false); _description = @"No model loaded";
        // llama.cpp logging is process-global. Install one collector once.
        static std::once_flag loggerOnce;
        std::call_once(loggerOnce, [] { llama_log_set(smol_llama_log, nullptr); });
        llama_backend_init();
    }
    return self;
}
- (BOOL)isLoaded { return _model != nullptr && _context != nullptr; }
- (NSString *)modelDescription { return _description; }
- (NSString *)runtimeDiagnostics { return smol_runtime_logs_snapshot(); }
- (BOOL)loadModelAtPath:(NSString *)path contextSize:(uint32_t)contextSize gpuLayers:(int32_t)gpuLayers threads:(int32_t)threads moeCacheSizeMB:(uint32_t)moeCacheSizeMB error:(NSError **)error {
    [self unload];
    smol_clear_runtime_logs();
    llama_model_params mp = llama_model_default_params();
    mp.n_gpu_layers = gpuLayers < 0 ? -1 : gpuLayers;
    mp.load_mode = LLAMA_LOAD_MODE_MMAP;
    // Match llama.cpp's -cmoe placement: keep MoE expert tensors in the CPU
    // buffer so the native context cache can copy routed experts to Metal.
    // The override is harmless for dense models (no tensor names match).
    static const char moeExpertTensorPattern[] = "\\.ffn_(up|down|gate|gate_up)_(ch|)exps";
    llama_model_tensor_buft_override moeExpertOverrides[] = {
        {moeExpertTensorPattern, ggml_backend_cpu_buffer_type()},
        {nullptr, nullptr}
    };
    if (moeCacheSizeMB > 0) {
        mp.tensor_buft_overrides = moeExpertOverrides;
    }
    std::string p(path.UTF8String ?: "");
    _model = llama_model_load_from_file(p.c_str(), mp);
    if (!_model) {
        if (error) *error = [NSError errorWithDomain:@"SmolMaxx.Llama" code:1 userInfo:@{NSLocalizedDescriptionKey:@"llama.cpp could not load this GGUF model. Check model compatibility and available memory."}];
        return NO;
    }
    llama_context_params cp = llama_context_default_params();
    cp.n_ctx = contextSize > 0 ? contextSize : 2048;
    cp.n_batch = 256;
    cp.n_ubatch = 128;
    cp.n_threads = threads > 0 ? threads : 4;
    cp.n_threads_batch = cp.n_threads;
    cp.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_AUTO;

    // llama.cpp v1.2.0 has a native experimental MoE expert cache. It only
    // applies to compatible MoE tensors/layer placements; it is not dense
    // layer streaming. Keep it opt-in and never pass it to dense models.
    const bool modelHasMoEExperts = smol_model_has_moe_experts(_model);
    const size_t requestedMoECacheBytes = modelHasMoEExperts
        ? (size_t)moeCacheSizeMB * 1024ull * 1024ull
        : 0;
    cp.moe_cache_size = requestedMoECacheBytes;
    cp.moe_cache_cpu_share = 0.0f;

    _context = llama_init_from_model(_model, cp);
    bool usedMoECacheFallback = false;
    if (!_context && requestedMoECacheBytes > 0) {
        // A model/backend may not support this experimental cache placement.
        // Retry with the normal llama.cpp context so opting in does not make
        // a model unusable when its cache cannot be initialized.
        cp.moe_cache_size = 0;
        _context = llama_init_from_model(_model, cp);
        usedMoECacheFallback = (_context != nullptr);
    }
    if (!_context) {
        llama_model_free(_model); _model = nullptr;
        if (error) *error = [NSError errorWithDomain:@"SmolMaxx.Llama" code:2 userInfo:@{NSLocalizedDescriptionKey:@"The model loaded, but its context could not be allocated. Try a smaller context window or model, or reduce the experimental MoE cache budget."}];
        return NO;
    }

    NSString *cacheStatus = @"";
    if (moeCacheSizeMB > 0 && !modelHasMoEExperts) {
        cacheStatus = @" · MoE cache skipped (dense model)";
    } else if (requestedMoECacheBytes > 0 && usedMoECacheFallback) {
        cacheStatus = @" · MoE cache unavailable; loaded without cache";
    } else if (requestedMoECacheBytes > 0) {
        cacheStatus = [NSString stringWithFormat:@" · MoE cache budget requested: %u MiB", moeCacheSizeMB];
    }
    _description = [NSString stringWithFormat:@"Loaded · %llu parameters · mmap%@", (unsigned long long)llama_model_n_params(_model), cacheStatus];
    return YES;
}
- (NSString *)formatChatMessages:(NSArray<NSDictionary<NSString *,NSString *> *> *)messages error:(NSError **)error {
    if (![self isLoaded]) { if (error) *error = [NSError errorWithDomain:@"SmolMaxx.Chat" code:1 userInfo:@{NSLocalizedDescriptionKey:@"Load a model before formatting chat."}]; return nil; }
    const char *chat_template = llama_model_chat_template(_model, nullptr);
    if (!chat_template || !chat_template[0]) { if (error) *error = [NSError errorWithDomain:@"SmolMaxx.Chat" code:2 userInfo:@{NSLocalizedDescriptionKey:@"This GGUF has no tokenizer.chat_template. Choose an Instruct/Chat model."}]; return nil; }
    std::vector<llama_chat_message> chat; chat.reserve(messages.count);
    for (NSDictionary<NSString *,NSString *> *item in messages) {
        NSString *role = item[@"role"] ?: @"user"; NSString *content = item[@"content"] ?: @"";
        if (content.length) chat.push_back({ role.UTF8String, content.UTF8String });
    }
    int32_t required = llama_chat_apply_template(chat_template, chat.data(), chat.size(), true, nullptr, 0);
    if (required <= 0) { if (error) *error = [NSError errorWithDomain:@"SmolMaxx.Chat" code:3 userInfo:@{NSLocalizedDescriptionKey:@"llama.cpp cannot apply this model's chat template."}]; return nil; }
    std::vector<char> buffer((size_t)required + 1, 0);
    int32_t written = llama_chat_apply_template(chat_template, chat.data(), chat.size(), true, buffer.data(), (int32_t)buffer.size());
    if (written < 0 || written > required) { if (error) *error = [NSError errorWithDomain:@"SmolMaxx.Chat" code:4 userInfo:@{NSLocalizedDescriptionKey:@"Chat template formatting failed."}]; return nil; }
    return [NSString stringWithUTF8String:buffer.data()];
}

- (NSString *)generate:(NSString *)prompt maxTokens:(int32_t)maxTokens temperature:(float)temperature onToken:(void (^)(NSString *))onToken {
    if (![self isLoaded]) return @"No model loaded. Import and load a GGUF model first.";
    _cancelled.store(false);
    const llama_vocab *vocab = llama_model_get_vocab(_model);
    std::string input(prompt.UTF8String ?: "");
    int32_t needed = llama_tokenize(vocab, input.c_str(), (int32_t)input.size(), nullptr, 0, true, true);
    if (needed == INT32_MIN || needed == 0) return @"Could not tokenize the prompt.";
    if (needed < 0) needed = -needed;
    std::vector<llama_token> tokens((size_t)needed);
    int32_t count = llama_tokenize(vocab, input.c_str(), (int32_t)input.size(), tokens.data(), needed, true, true);
    if (count <= 0) return @"Prompt tokenization failed.";
    tokens.resize((size_t)count);
    llama_memory_clear(llama_get_memory(_context), true);
    llama_batch batch = llama_batch_get_one(tokens.data(), (int32_t)tokens.size());
    if (llama_decode(_context, batch) != 0) return @"Prompt is too large for the selected context or decode failed.";
    llama_sampler_chain_params sp = llama_sampler_chain_default_params();
    llama_sampler *sampler = llama_sampler_chain_init(sp);
    llama_sampler_chain_add(sampler, llama_sampler_init_top_k(40));
    llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.92f, 1));
    llama_sampler_chain_add(sampler, llama_sampler_init_temp(temperature));
    llama_sampler_chain_add(sampler, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
    std::string output;
    for (int32_t i = 0; i < maxTokens && !_cancelled.load(); ++i) {
        llama_token token = llama_sampler_sample(sampler, _context, -1);
        if (token == llama_vocab_eos(vocab) || token == llama_vocab_eot(vocab)) break;
        char piece[512];
        int32_t n = llama_token_to_piece(vocab, token, piece, sizeof(piece), 0, true);
        if (n > 0) {
            output.append(piece, (size_t)n);
            if (onToken) onToken([NSString stringWithUTF8String:output.c_str()] ?: @"");
        }
        batch = llama_batch_get_one(&token, 1);
        if (llama_decode(_context, batch) != 0) break;
    }
    llama_sampler_free(sampler);
    return [NSString stringWithUTF8String:output.c_str()] ?: @"";
}
- (void)stop { _cancelled.store(true); }
- (void)unload {
    if (_context) { llama_free(_context); _context = nullptr; }
    if (_model) { llama_model_free(_model); _model = nullptr; }
    _description = @"No model loaded";
}
- (void)dealloc { [self unload]; llama_backend_free(); }
@end
