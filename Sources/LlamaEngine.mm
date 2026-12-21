#import "LlamaEngine.h"
#include "llama.h"
#include <atomic>
#include <string>
#include <vector>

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
        llama_backend_init();
    }
    return self;
}
- (BOOL)isLoaded { return _model != nullptr && _context != nullptr; }
- (NSString *)modelDescription { return _description; }
- (BOOL)loadModelAtPath:(NSString *)path contextSize:(uint32_t)contextSize gpuLayers:(int32_t)gpuLayers threads:(int32_t)threads error:(NSError **)error {
    [self unload];
    llama_model_params mp = llama_model_default_params();
    mp.n_gpu_layers = gpuLayers < 0 ? -1 : gpuLayers;
    mp.load_mode = LLAMA_LOAD_MODE_MMAP;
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
    _context = llama_init_from_model(_model, cp);
    if (!_context) {
        llama_model_free(_model); _model = nullptr;
        if (error) *error = [NSError errorWithDomain:@"SmolMaxx.Llama" code:2 userInfo:@{NSLocalizedDescriptionKey:@"The model loaded, but its context could not be allocated. Try a smaller context window or model."}];
        return NO;
    }
    _description = [NSString stringWithFormat:@"Loaded · %llu parameters · mmap", (unsigned long long)llama_model_n_params(_model)];
    return YES;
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
