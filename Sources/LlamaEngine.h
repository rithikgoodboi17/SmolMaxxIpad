#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@interface LlamaEngine : NSObject
@property(nonatomic, readonly, getter=isLoaded) BOOL loaded;
@property(nonatomic, readonly) NSString *modelDescription;
@property(nonatomic, readonly) NSString *runtimeDiagnostics;
- (BOOL)loadModelAtPath:(NSString *)path contextSize:(uint32_t)contextSize gpuLayers:(int32_t)gpuLayers threads:(int32_t)threads moeCacheSizeMB:(uint32_t)moeCacheSizeMB error:(NSError **)error;
- (nullable NSString *)formatChatMessages:(NSArray<NSDictionary<NSString *, NSString *> *> *)messages error:(NSError **)error;
- (NSString *)generate:(NSString *)prompt maxTokens:(int32_t)maxTokens temperature:(float)temperature onToken:(void (^)(NSString *snapshot))onToken;
- (void)stop;
- (void)unload;
@end
NS_ASSUME_NONNULL_END
