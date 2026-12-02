/**
 * Script-mode executor: proves the on-device plumbing (self HTTP -> WDA routes ->
 * other apps) before the model-driven loop is wired in.
 */

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface DSHEngine : NSObject

/** Base URL of the WDA server that hosts this code (e.g. http://127.0.0.1:8100). */
+ (nullable NSString *)resolveBaseURL;

/** Runs a list of primitive actions, appending human readable lines through `log`. */
+ (NSDictionary *)runScript:(NSArray<NSString *> *)script
                        job:(NSMutableDictionary *)job
                        log:(void (^)(NSString *))log;

/** Model-driven loop once the transport is verified. */
+ (NSDictionary *)runGoal:(NSString *)goal
                      cfg:(NSDictionary *)cfg
                      job:(NSMutableDictionary *)job
                      log:(void (^)(NSString *))log;

/** Brings the DSH app back to the foreground. */
+ (BOOL)activateSelfWithBase:(NSString *)base;

@end

NS_ASSUME_NONNULL_END
