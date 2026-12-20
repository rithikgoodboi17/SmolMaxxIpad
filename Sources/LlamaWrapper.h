#ifndef LlamaWrapper_h
#define LlamaWrapper_h

#import <Foundation/Foundation.h>

@interface LlamaWrapper : NSObject

- (instancetype)initWithModelPath:(NSString *)modelPath
                      contextSize:(int)contextSize
                        threads:(int)threads
                      gpuLayers:(int)gpuLayers
                        error:(NSError **)error;

- (NSString *)chatWithSystem:(NSString *)systemPrompt
                userMessage:(NSString *)userMessage
                 maxTokens:(int)maxTokens
                temperature:(float)temperature;

- (void)cancelGeneration;
- (void)releaseModel;

@end

#endif