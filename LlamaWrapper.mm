#import "LlamaWrapper.h"
#import <Foundation/Foundation.h>
#import <vector>
#import <string>
#import <thread>
#import <atomic>
#import <mutex>

// llama.cpp C API
extern "C" {
#include "llama.h"
}

@interface LlamaWrapper() {
    struct llama_context *ctx;
    llama_model *model;
    std::thread *genThread;
    std::atomic<bool> cancelFlag;
    NSMutableArray<NSString *> *history;
    int contextSize;
}
@end

@implementation LlamaWrapper

- (instancetype)init {
    self = [super init];
    if (!self) return nil;

    ctx = nil;
    model = nil;
    genThread = nil;
    cancelFlag = NO;
    history = [NSMutableArray array];
    contextSize = 4096;

    return self;
}

- (BOOL)initWithModelPath:(NSString *)modelPath
            contextSize:(int)ctxSize
              threads:(int)threads
            gpuLayers:(int)gpuLayers
              error:(NSError **)error {
    std::string path = [modelPath UTF8String];

    llama_model_params modelParams = llama_model_default_params();
    modelParams.n_threads = threads > 0 ? threads : std::thread::hardware_concurrency();
    modelParams.n_gpu_layers = gpuLayers > 0 ? gpuLayers : 0;
    modelParams.mmap = true;

    model = llama_load_model_from_file(path.c_str(), modelParams);
    if (!model) {
        if (error) {
            *error = [NSError errorWithDomain:@"LlamaWrapper"
                                         code:1
                                     userInfo:@{NSLocalizedDescriptionKey: @"Failed to load model file"}];
        }
        return NO;
    }

    llama_context_params ctxParams = llama_context_default_params();
    ctxParams.n_ctx = ctxSize > 0 ? ctxSize : 4096;
    ctxParams.seed = -1;
    ctxParams.n_threads = modelParams.n_threads;
    ctxParams.n_threads_batch = modelParams.n_threads;
    ctxParams.n_gpu_layers = modelParams.n_gpu_layers;

    ctx = llama_new_context_with_model(model, ctxParams);
    if (!ctx) {
        llama_free_model(model);
        model = nil;
        if (error) {
            *error = [NSError errorWithDomain:@"LlamaWrapper"
                                         code:2
                                     userInfo:@{NSLocalizedDescriptionKey: @"Failed to create context"}];
        }
        return NO;
    }

    contextSize = ctxSize > 0 ? ctxSize : 4096;
    return YES;
}

- (NSString *)chatWithSystem:(NSString *)systemPrompt
                userMessage:(NSString *)userMessage
                 maxTokens:(int)maxTokens
                temperature:(float)temperature {
    if (!ctx || !model) {
        return @"Model not loaded";
    }

    std::string sys = systemPrompt ? [systemPrompt UTF8String] : "";
    std::string usr = userMessage ? [userMessage UTF8String] : "";

    cancelFlag = NO;

    // Tokenize system + user
    std::vector<llama_token> tokens;
    {
        auto tokenizeText = [&](const std::string &text, bool addBos) {
            std::vector<llama_token> tk(text.size() * 2 + 16);
            int n = llama_tokenize(model, text.c_str(), tk.data(), tk.size(), addBos);
            if (n < 0) return std::vector<llama_token>();
            tk.resize(n);
            return tk;
        };

        auto sysTokens = tokenizeText(sys, true);
        auto usrTokens = tokenizeText(usr, false);

        tokens.insert(tokens.end(), sysTokens.begin(), sysTokens.end());
        tokens.insert(tokens.end(), usrTokens.begin(), usrTokens.end());
    }

    // Prefill
    if (!tokens.empty()) {
        if (llama_decode(ctx, tokens.data(), tokens.size()) != 0) {
            return @"Decode failed";
        }
    }

    // Generate autoregressively
    std::string result;
    int nTokens = 0;

    while (!cancelFlag && (maxTokens <= 0 || nTokens < maxTokens)) {
        llama_token id = llama_sample_token(ctx);

        if (id == llama_token_eos(model)) break;

        if (llama_decode(ctx, &id, 1) != 0) break;

        char buf[128];
        int n = llama_token_to_piece(model, id, buf, sizeof(buf), 0, false);
        if (n > 0) {
            result.append(buf, n);
            nTokens++;
        }
    }

    return [NSString stringWithUTF8String:result.c_str()];
}

- (void)cancelGeneration {
    cancelFlag = YES;
}

- (void)releaseModel {
    cancelFlag = YES;
    if (genThread && genThread->joinable()) {
        genThread->join();
    }
    if (ctx) {
        llama_free(ctx);
        ctx = nil;
    }
    if (model) {
        llama_free_model(model);
        model = nil;
    }
    [history removeAllObjects];
}

- (void)dealloc {
    [self releaseModel];
    [super dealloc];
}

@end