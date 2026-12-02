/**
 * In-memory job store + serial worker for the on-device DSH agent.
 */

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface DSHJobs : NSObject

/** Creates a job and schedules it. Returns the job id. */
+ (nullable NSString *)submit:(NSDictionary *)payload error:(NSString **)errorMessage;

/** JSON-safe snapshot of one job (nil when unknown). */
+ (nullable NSDictionary *)snapshot:(NSString *)jobId;

/** All jobs, newest first. */
+ (NSArray<NSDictionary *> *)list;

/** Requests cancellation; returns NO when the job is unknown. */
+ (BOOL)stop:(NSString *)jobId;

@end

NS_ASSUME_NONNULL_END
