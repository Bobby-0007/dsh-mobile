#import "DSHHTTP.h"

static NSURLSession *DSHSession(void)
{
  static NSURLSession *session;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.timeoutIntervalForRequest = 60;
    config.timeoutIntervalForResource = 180;
    config.requestCachePolicy = NSURLRequestReloadIgnoringLocalAndRemoteCacheData;
    config.HTTPShouldSetCookies = NO;
    session = [NSURLSession sessionWithConfiguration:config];
  });
  return session;
}

@implementation DSHHTTP

+ (id)request:(NSString *)method
           URL:(NSString *)url
          body:(id)body
       timeout:(NSTimeInterval)timeout
    statusCode:(NSInteger *)statusCode
         error:(NSError **)error
{
  NSURL *target = [NSURL URLWithString:url];
  if (target == nil) {
    if (error) {
      *error = [NSError errorWithDomain:@"DSHHTTP"
                                   code:1
                               userInfo:@{NSLocalizedDescriptionKey: @"invalid URL"}];
    }
    return nil;
  }

  NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:target];
  request.HTTPMethod = method;
  request.timeoutInterval = timeout;

  if (body != nil) {
    NSError *encodeError = nil;
    NSData *payload = [NSJSONSerialization dataWithJSONObject:body options:0 error:&encodeError];
    if (payload == nil) {
      if (error) {
        *error = encodeError;
      }
      return nil;
    }
    request.HTTPBody = payload;
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
  } else if (![method isEqualToString:@"GET"]) {
    request.HTTPBody = [NSData data];
  }
  [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];

  dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
  __block NSData *responseData = nil;
  __block NSInteger code = 0;
  __block NSError *transportError = nil;

  NSURLSessionDataTask *task =
    [DSHSession() dataTaskWithRequest:request
                    completionHandler:^(NSData *data, NSURLResponse *response, NSError *err) {
                      responseData = data;
                      transportError = err;
                      if ([response isKindOfClass:NSURLResponse.class]) {
                        code = ((NSHTTPURLResponse *)response).statusCode;
                      }
                      dispatch_semaphore_signal(semaphore);
                    }];
  [task resume];

  long waited = dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW,
                                                                (int64_t)((timeout + 5) * NSEC_PER_SEC)));
  if (waited != 0) {
    [task cancel];
    if (statusCode) {
      *statusCode = 0;
    }
    if (error) {
      *error = [NSError errorWithDomain:@"DSHHTTP"
                                   code:2
                               userInfo:@{NSLocalizedDescriptionKey: @"request timed out"}];
    }
    return nil;
  }

  if (statusCode) {
    *statusCode = code;
  }
  if (transportError != nil) {
    if (error) {
      *error = transportError;
    }
    return nil;
  }
  if (responseData.length == 0) {
    return @{};
  }

  id json = [NSJSONSerialization JSONObjectWithData:responseData options:0 error:NULL];
  if (json != nil) {
    return json;
  }
  return [[NSString alloc] initWithData:responseData encoding:NSUTF8StringEncoding] ?: @{};
}

@end
