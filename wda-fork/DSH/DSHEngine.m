#import "DSHEngine.h"

#import "DSHHTTP.h"

#import <CommonCrypto/CommonDigest.h>
#import <WebDriverAgentLib/FBConfiguration.h>

static NSString *const DSHDSHBundleId = @"com.yg.dshmobile";

@interface DSHEngine (Internal)
+ (NSDictionary *)ensureSessionWithBase:(NSString *)base error:(NSError **)error;
+ (id)call:(NSString *)method
        base:(NSString *)base
        path:(NSString *)path
        body:(id)body
     timeout:(NSTimeInterval)timeout
     error:(NSError **)error;
+ (NSDictionary *)tapPayloadAtX:(double)x y:(double)y;
+ (NSString *)hashOfString:(NSString *)text;
@end


@implementation DSHEngine

#pragma mark - Base URL / session

+ (NSString *)resolveBaseURL
{
  NSRange range = FBConfiguration.sharedInstance.bindingPortRange;
  if (range.length == 0) {
    range = NSMakeRange(8100, 1);
  }
  for (NSUInteger offset = 0; offset < range.length; offset++) {
    NSInteger port = (NSInteger)range.location + (NSInteger)offset;
    NSString *base = [NSString stringWithFormat:@"http://127.0.0.1:%ld", (long)port];
    NSInteger code = 0;
    id response = [DSHHTTP request:@"GET"
                               URL:[base stringByAppendingString:@"/dsh/ping"]
                              body:nil
                           timeout:2
                        statusCode:&code
                             error:NULL];
    if (code == 200 && [response isKindOfClass:NSDictionary.class]) {
      return base;
    }
  }
  return nil;
}

+ (NSDictionary *)ensureSessionWithBase:(NSString *)base error:(NSError **)error
{
  NSInteger code = 0;
  id response = [DSHHTTP request:@"POST"
                             URL:[base stringByAppendingString:@"/session"]
                            body:@{@"capabilities": @{}}
                         timeout:20
                      statusCode:&code
                           error:error];
  if (![response isKindOfClass:NSDictionary.class]) {
    return nil;
  }
  NSDictionary *value = [response[@"value"] isKindOfClass:NSDictionary.class] ? response[@"value"] : nil;
  if (value[@"sessionId"] != nil) {
    return value;
  }
  if (error) {
    NSString *message = value[@"message"] ?: @"session creation failed";
    *error = [NSError errorWithDomain:@"DSHEngine"
                                 code:3
                             userInfo:@{NSLocalizedDescriptionKey: message}];
  }
  return nil;
}

+ (id)call:(NSString *)method
        base:(NSString *)base
        path:(NSString *)path
        body:(id)body
     timeout:(NSTimeInterval)timeout
     error:(NSError **)error
{
  NSInteger code = 0;
  id response = [DSHHTTP request:method
                             URL:[base stringByAppendingString:path]
                            body:body
                         timeout:timeout
                      statusCode:&code
                           error:error];
  if (![response isKindOfClass:NSDictionary.class]) {
    if (error && *error == nil) {
      *error = [NSError errorWithDomain:@"DSHEngine"
                                   code:4
                               userInfo:@{NSLocalizedDescriptionKey:
                                            [NSString stringWithFormat:@"%@ %@ -> no JSON body",
                                             method, path]}];
    }
    return nil;
  }
  id value = response[@"value"];
  if ([value isKindOfClass:NSDictionary.class] && value[@"error"] != nil) {
    if (error) {
      *error = [NSError errorWithDomain:@"DSHEngine"
                                   code:5
                               userInfo:@{NSLocalizedDescriptionKey:
                                            [NSString stringWithFormat:@"%@ %@ -> %@: %@",
                                             method, path, value[@"error"], value[@"message"] ?: @""]}];
    }
    return nil;
  }
  return value ?: @{};
}

+ (BOOL)activateSelfWithBase:(NSString *)base
{
  NSError *error = nil;
  NSDictionary *session = [self ensureSessionWithBase:base error:&error];
  NSString *sessionId = session[@"sessionId"];
  if (sessionId == nil) {
    return NO;
  }
  id result = [self call:@"POST"
                    base:base
                    path:[NSString stringWithFormat:@"/session/%@/wda/apps/activate", sessionId]
                    body:@{@"bundleId": DSHDSHBundleId}
                 timeout:20
                 error:&error];
  return result != nil;
}

#pragma mark - W3C touch helpers

+ (NSDictionary *)tapPayloadAtX:(double)x y:(double)y
{
  return
  @{
    @"actions": @[
        @{
          @"type": @"pointer",
          @"id": @"finger1",
          @"parameters": @{@"pointerType": @"touch"},
          @"actions": @[
              @{@"type": @"pointerMove", @"duration": @0, @"x": @(x), @"y": @(y)},
              @{@"type": @"pointerDown", @"button": @0},
              @{@"type": @"pause", @"duration": @60},
              @{@"type": @"pointerUp", @"button": @0},
          ],
        },
    ],
  };
}

+ (NSString *)hashOfString:(NSString *)text
{
  NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
  unsigned char digest[CC_SHA256_DIGEST_LENGTH];
  CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
  NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
  for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
    [hex appendFormat:@"%02x", digest[i]];
  }
  return hex;
}

#pragma mark - Script runner

+ (NSDictionary *)runScript:(NSArray<NSString *> *)script
                        job:(NSMutableDictionary *)job
                        log:(void (^)(NSString *))log
{
  NSString *base = [self resolveBaseURL];
  if (base == nil) {
    log(@"cannot locate own WDA server");
    return @{@"status": @"failed", @"error": @"cannot locate own WDA server"};
  }
  log([NSString stringWithFormat:@"base=%@", base]);

  NSError *error = nil;
  NSDictionary *session = [self ensureSessionWithBase:base error:&error];
  NSString *sessionId = session[@"sessionId"];
  if (sessionId == nil) {
    log([NSString stringWithFormat:@"session failed: %@", error.localizedDescription]);
    return @{@"status": @"failed", @"error": error.localizedDescription ?: @"session failed"};
  }
  log([NSString stringWithFormat:@"session=%@", sessionId]);

  NSMutableArray *records = [NSMutableArray array];

  for (NSString *raw in script) {
    NSString *line = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (line.length == 0) {
      continue;
    }
    if ([job[@"stopRequested"] boolValue]) {
      log(@"stopped by request");
      return @{@"status": @"stopped", @"records": records};
    }

    NSString *verb = line;
    NSString *argument = @"";
    NSRange colon = [line rangeOfString:@":"];
    if (colon.location != NSNotFound) {
      verb = [line substringToIndex:colon.location];
      argument = [line substringFromIndex:colon.location + 1];
    }

    NSError *stepError = nil;
    NSString *outcome = nil;

    if ([verb isEqualToString:@"launch"] || [verb isEqualToString:@"activate"]) {
      NSString *path = [NSString stringWithFormat:@"/session/%@/wda/apps/%@", sessionId, verb];
      id result = [self call:@"POST" base:base path:path body:@{@"bundleId": argument} timeout:30 error:&stepError];
      outcome = result != nil ? [NSString stringWithFormat:@"%@ %@ ok", verb, argument]
                              : stepError.localizedDescription;
    } else if ([verb isEqualToString:@"home"]) {
      id result = [self call:@"POST"
                        base:base
                        path:[NSString stringWithFormat:@"/session/%@/wda/homescreen", sessionId]
                        body:nil
                     timeout:20
                     error:&stepError];
      outcome = result != nil ? @"home ok" : stepError.localizedDescription;
    } else if ([verb isEqualToString:@"wait"]) {
      double seconds = argument.doubleValue;
      [NSThread sleepForTimeInterval:MAX(0, MIN(seconds, 30))];
      outcome = [NSString stringWithFormat:@"waited %.1fs", seconds];
    } else if ([verb isEqualToString:@"source"]) {
      id result = [self call:@"GET"
                        base:base
                        path:[NSString stringWithFormat:@"/session/%@/source", sessionId]
                        body:nil
                     timeout:25
                     error:&stepError];
      if ([result isKindOfClass:NSString.class]) {
        outcome = [NSString stringWithFormat:@"source %lu chars sha=%@@",
                   (unsigned long)[(NSString *)result length],
                   [[self hashOfString:result] substringToIndex:16]];
      } else {
        outcome = stepError.localizedDescription ?: @"source unavailable";
      }
    } else if ([verb isEqualToString:@"tap"]) {
      NSArray *parts = [argument componentsSeparatedByString:@","];
      if (parts.count == 2) {
        double x = parts[0].doubleValue;
        double y = parts[1].doubleValue;
        id result = [self call:@"POST"
                          base:base
                          path:[NSString stringWithFormat:@"/session/%@/actions", sessionId]
                          body:[self tapPayloadAtX:x y:y]
                       timeout:20
                       error:&stepError];
        outcome = result != nil ? [NSString stringWithFormat:@"tapped %.0f,%.0f", x, y]
                                : stepError.localizedDescription;
      } else {
        outcome = @"tap needs x,y";
      }
    } else if ([verb isEqualToString:@"openurl"]) {
      id result = [self call:@"POST"
                        base:base
                        path:[NSString stringWithFormat:@"/session/%@/url", sessionId]
                        body:@{@"url": argument}
                     timeout:25
                     error:&stepError];
      outcome = result != nil ? [NSString stringWithFormat:@"opened %@", argument]
                              : stepError.localizedDescription;
    } else if ([verb isEqualToString:@"activeapp"]) {
      id result = [self call:@"GET"
                        base:base
                        path:[NSString stringWithFormat:@"/session/%@/wda/activeAppInfo", sessionId]
                        body:nil
                     timeout:20
                     error:&stepError];
      outcome = [result isKindOfClass:NSDictionary.class]
                  ? [NSString stringWithFormat:@"active=%@ pid=%@",
                     result[@"bundleId"] ?: @"", result[@"pid"] ?: @""]
                  : (stepError.localizedDescription ?: @"active app unknown");
    } else if ([verb isEqualToString:@"returnself"]) {
      BOOL ok = [self activateSelfWithBase:base];
      outcome = ok ? @"returned to DSH app" : @"failed to activate DSH app";
    } else {
      outcome = [NSString stringWithFormat:@"unknown action: %@", line];
    }

    NSDictionary *record = @{@"action": line, @"outcome": outcome ?: @""};
    [records addObject:record];
    log([NSString stringWithFormat:@"%@ -> %@", line, outcome ?: @""]);
  }

  return @{@"status": @"succeeded", @"records": records};
}

#pragma mark - Goal runner (next milestone)

+ (NSDictionary *)runGoal:(NSString *)goal
                      cfg:(NSDictionary *)cfg
                      job:(NSMutableDictionary *)job
                      log:(void (^)(NSString *))log
{
  log(@"goal mode is not wired into this build; submit cfg.script instead");
  return @{@"status": @"failed", @"error": @"goal mode not implemented in this build"};
}

@end
