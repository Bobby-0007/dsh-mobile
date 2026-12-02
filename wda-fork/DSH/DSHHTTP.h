/**
 * Minimal synchronous HTTP client used by the on-device DSH agent.
 * All calls are expected to originate from the DSH worker queue (never the main queue),
 * because WebDriverAgent serves its own routes on the main queue.
 */

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface DSHHTTP : NSObject

/**
 Performs a synchronous request. Returns a parsed JSON object for JSON responses,
 the body string for text responses, or nil on transport failure.

 @param body Object serialized as JSON when non-nil
 @param statusCode Optional out-pointer for the HTTP status (0 on transport failure)
 */
+ (nullable id)request:(NSString *)method
                   URL:(NSString *)url
                  body:(nullable id)body
               timeout:(NSTimeInterval)timeout
            statusCode:(nullable NSInteger *)statusCode
                 error:(NSError *_Nullable *_Nullable)error;

@end

NS_ASSUME_NONNULL_END
