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
+ (double)doubleValue:(id)value;
+ (NSString *)stringValue:(id)value;
+ (BOOL)isActionableType:(NSString *)type;
+ (BOOL)isNoiseType:(NSString *)type;
+ (NSArray<NSDictionary *> *)elementsFromSource:(NSString *)xml;
+ (NSArray<NSDictionary *> *)rankedElementsFromSource:(NSString *)xml;
+ (NSString *)textsFromSource:(NSString *)xml;
+ (NSString *)trimmed:(NSString *)text limit:(NSUInteger)limit;
+ (NSString *)describeElements:(NSArray<NSDictionary *> *)elements;
+ (NSString *)goalSystemPrompt;
+ (NSDictionary *)extractJSONObject:(NSString *)text;
+ (NSDictionary *)askModel:(NSString *)prompt cfg:(NSDictionary *)cfg error:(NSError **)error;
+ (NSDictionary *)executeAction:(NSDictionary *)action
                           base:(NSString *)base
                        session:(NSString *)sessionId
                       elements:(NSArray<NSDictionary *> *)elements;
+ (NSString *)messagesPayloadForPrompt:(NSString *)prompt
                                 model:(NSString *)model
                                 cfg:(NSDictionary *)cfg;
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

+ (double)doubleValue:(id)value
{
  if ([value isKindOfClass:NSNumber.class]) {
    return [(NSNumber *)value doubleValue];
  }
  if ([value isKindOfClass:NSString.class]) {
    return [(NSString *)value doubleValue];
  }
  return -1;
}

+ (NSString *)stringValue:(id)value
{
  if ([value isKindOfClass:NSString.class]) {
    return value;
  }
  if ([value isKindOfClass:NSNumber.class]) {
    return [(NSNumber *)value stringValue];
  }
  return @"";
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
        double x = [parts[0] doubleValue];
        double y = [parts[1] doubleValue];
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

#pragma mark - Observation

+ (NSArray<NSDictionary *> *)elementsFromSource:(NSString *)xml
{
  NSMutableArray *raw = [NSMutableArray array];
  NSRegularExpression *tagRegex =
    [NSRegularExpression regularExpressionWithPattern:@"<XCUIElementType([A-Za-z]+)([^>]*)>"
                                              options:0
                                                error:NULL];
  NSRegularExpression *attrRegex =
    [NSRegularExpression regularExpressionWithPattern:@"([A-Za-z_][A-Za-z0-9_]*)=\"([^\"]*)\""
                                              options:0
                                                error:NULL];

  NSArray *tags = [tagRegex matchesInString:xml options:0 range:NSMakeRange(0, xml.length)];
  for (NSTextCheckingResult *tag in tags) {
    NSString *type = [xml substringWithRange:[tag rangeAtIndex:1]];
    NSString *attributes = [xml substringWithRange:[tag rangeAtIndex:2]];
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    NSArray *pairs = [attrRegex matchesInString:attributes
                                        options:0
                                          range:NSMakeRange(0, attributes.length)];
    for (NSTextCheckingResult *pair in pairs) {
      values[[attributes substringWithRange:[pair rangeAtIndex:1]]] =
        [attributes substringWithRange:[pair rangeAtIndex:2]];
    }

    if (![values[@"visible"] isEqualToString:@"true"]) {
      continue;
    }
    if ([values[@"enabled"] isEqualToString:@"false"]) {
      continue;
    }
    double x = [values[@"x"] doubleValue];
    double y = [values[@"y"] doubleValue];
    double width = [values[@"width"] doubleValue];
    double height = [values[@"height"] doubleValue];
    if (width <= 0 || height <= 0) {
      continue;
    }

    [raw addObject:@{
      @"type": type,
      @"label": values[@"label"] ?: @"",
      @"name": values[@"name"] ?: @"",
      @"value": values[@"value"] ?: @"",
      @"x": @(x),
      @"y": @(y),
      @"w": @(width),
      @"h": @(height),
    }];
  }
  return raw;
}

+ (BOOL)isActionableType:(NSString *)type
{
  static NSSet *set;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    set = [NSSet setWithArray:@[
      @"Button", @"Cell", @"Link", @"Icon", @"Tab", @"Switch", @"Toggle",
      @"TextField", @"SecureTextField", @"SearchField", @"TextView",
      @"Slider", @"StaticText", @"Image", @"MenuItem", @"SegmentedControl",
    ]];
  });
  return [set containsObject:type];
}

+ (BOOL)isNoiseType:(NSString *)type
{
  static NSSet *set;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    set = [NSSet setWithArray:@[
      @"Other", @"Window", @"Application", @"WebView", @"Table", @"CollectionView",
      @"ScrollView", @"Group", @"NavigationBar", @"Toolbar", @"StatusBar", @"TabBar",
      @"Keyboard", @"PageIndicator", @"Sheet", @"Popover", @"Alert", @"ScrollBar",
      @"ActivityIndicator", @"ProgressIndicator", @"SplitGroup", @"SplitterBar",
      @"LayoutArea", @"LayoutItem", @"Drawer", @"MenuBar", @"MenuBarItem",
    ]];
  });
  return [set containsObject:type];
}

+ (NSString *)textsFromSource:(NSString *)xml
{
  NSArray *raw = [self elementsFromSource:xml];
  NSMutableArray *lines = [NSMutableArray array];
  NSMutableSet *seen = [NSMutableSet set];
  NSUInteger total = 0;
  for (NSDictionary *item in raw) {
    NSString *type = item[@"type"];
    if ([self isNoiseType:type]) {
      continue;
    }
    NSString *label = item[@"label"];
    if (label.length == 0) {
      label = item[@"value"];
    }
    label = [[label stringByReplacingOccurrencesOfString:@"\n" withString:@" "] stringByTrimmingCharactersInSet:
             [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (label.length < 2) {
      continue;
    }
    if ([seen containsObject:label]) {
      continue;
    }
    [seen addObject:label];
    NSString *flat = label.length > 160 ? [[label substringToIndex:160] stringByAppendingString:@"…"] : label;
    total += flat.length + 1;
    if (total > 4000 || lines.count >= 120) {
      break;
    }
    [lines addObject:flat];
  }
  return [lines componentsJoinedByString:@" | "];
}

+ (NSString *)trimmed:(NSString *)text limit:(NSUInteger)limit
{
  NSString *flat = [[text stringByReplacingOccurrencesOfString:@"\n" withString:@" "]
                    stringByReplacingOccurrencesOfString:@"\t" withString:@" "];
  if (flat.length > limit) {
    return [[flat substringToIndex:limit] stringByAppendingString:@"…"];
  }
  return flat;
}

+ (NSArray<NSDictionary *> *)rankedElementsFromSource:(NSString *)xml
{
  NSArray *raw = [self elementsFromSource:xml];
  NSMutableArray *actionable = [NSMutableArray array];
  NSMutableArray *passive = [NSMutableArray array];
  for (NSDictionary *item in raw) {
    if ([self isNoiseType:item[@"type"]]) {
      continue;
    }
    if ([self isActionableType:item[@"type"]]) {
      [actionable addObject:item];
    } else {
      [passive addObject:item];
    }
  }
  NSArray *sorted = [actionable arrayByAddingObjectsFromArray:passive];

  NSMutableArray *result = [NSMutableArray array];
  NSUInteger index = 0;
  for (NSDictionary *item in sorted) {
    if (index >= 320) {
      break;
    }
    double x = [item[@"x"] doubleValue];
    double y = [item[@"y"] doubleValue];
    double w = [item[@"w"] doubleValue];
    double h = [item[@"h"] doubleValue];
    NSMutableDictionary *entry = [item mutableCopy];
    entry[@"id"] = [NSString stringWithFormat:@"e%lu", (unsigned long)index];
    entry[@"cx"] = @(x + w / 2.0);
    entry[@"cy"] = @(y + h / 2.0);
    entry[@"rect"] = [NSString stringWithFormat:@"%.0f,%.0f,%.0f,%.0f", x, y, w, h];
    [result addObject:entry];
    index++;
  }
  return result;
}

+ (NSString *)describeElements:(NSArray<NSDictionary *> *)elements
{
  NSMutableString *text = [NSMutableString string];
  for (NSDictionary *item in elements) {
    [text appendFormat:@"%@ %@ label=\"%@\" name=\"%@\" value=\"%@\" rect=%@ point=%.0f,%.0f\n",
     item[@"id"], item[@"type"],
     [self trimmed:item[@"label"] limit:80],
     [self trimmed:item[@"name"] limit:60],
     [self trimmed:item[@"value"] limit:80],
     item[@"rect"],
     [item[@"cx"] doubleValue], [item[@"cy"] doubleValue]];
  }
  return text;
}

#pragma mark - Model transport

+ (NSString *)messagesPayloadForPrompt:(NSString *)prompt
                                 model:(NSString *)model
                                 cfg:(NSDictionary *)cfg
{
  NSDictionary *body =
  @{
    @"model": model,
    @"messages": @[
        @{@"role": @"system", @"content": prompt},
    ],
    @"temperature": @0,
  };
  NSData *data = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];
  return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

+ (NSDictionary *)extractJSONObject:(NSString *)text
{
  NSUInteger start = [text rangeOfString:@"{"].location;
  NSUInteger end = [text rangeOfString:@"}" options:NSBackwardsSearch].location;
  if (start == NSNotFound || end == NSNotFound || end <= start) {
    return nil;
  }
  NSString *slice = [text substringWithRange:NSMakeRange(start, end - start + 1)];
  NSData *data = [slice dataUsingEncoding:NSUTF8StringEncoding];
  id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
  return [parsed isKindOfClass:NSDictionary.class] ? parsed : nil;
}

+ (NSDictionary *)askModel:(NSString *)prompt cfg:(NSDictionary *)cfg error:(NSError **)error
{
  NSString *base = cfg[@"modelBase"] ?: cfg[@"base"];
  NSString *model = cfg[@"model"];
  NSString *key = cfg[@"key"] ?: cfg[@"apiKey"];
  if (base.length == 0 || model.length == 0) {
    if (error) {
      *error = [NSError errorWithDomain:@"DSHEngine"
                                   code:10
                               userInfo:@{NSLocalizedDescriptionKey:
                                            @"cfg needs modelBase and model"}];
    }
    return nil;
  }

  NSString *root = [base hasSuffix:@"/"] ? [base substringToIndex:base.length - 1] : base;
  NSString *url = [base hasSuffix:@"/chat/completions"]
                    ? base
                    : [root stringByAppendingString:@"/chat/completions"];

  NSURL *target = [NSURL URLWithString:url];
  if (target == nil) {
    if (error) {
      *error = [NSError errorWithDomain:@"DSHEngine"
                                   code:11
                               userInfo:@{NSLocalizedDescriptionKey: @"invalid modelBase"}];
    }
    return nil;
  }

  NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:target];
  request.HTTPMethod = @"POST";
  request.timeoutInterval = 90;
  [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
  if (key.length > 0) {
    [request setValue:[@"Bearer " stringByAppendingString:key] forHTTPHeaderField:@"Authorization"];
  }
  request.HTTPBody = [[self messagesPayloadForPrompt:prompt model:model cfg:cfg]
                      dataUsingEncoding:NSUTF8StringEncoding];

  dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
  __block NSData *payload = nil;
  __block NSError *transportError = nil;
  __block NSInteger status = 0;
  NSURLSessionDataTask *task =
    [NSURLSession.sharedSession dataTaskWithRequest:request
                                 completionHandler:^(NSData *data, NSURLResponse *response, NSError *err) {
                                   payload = data;
                                   transportError = err;
                                   if ([response isKindOfClass:NSHTTPURLResponse.class]) {
                                     status = ((NSHTTPURLResponse *)response).statusCode;
                                   }
                                   dispatch_semaphore_signal(semaphore);
                                 }];
  [task resume];
  dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, (int64_t)95 * NSEC_PER_SEC));

  if (transportError != nil) {
    if (error) {
      *error = transportError;
    }
    return nil;
  }
  if (status < 200 || status >= 300) {
    NSString *text = payload.length > 0 ? [[NSString alloc] initWithData:payload encoding:NSUTF8StringEncoding] : @"";
    if (error) {
      *error = [NSError errorWithDomain:@"DSHEngine"
                                   code:12
                               userInfo:@{NSLocalizedDescriptionKey:
                                            [NSString stringWithFormat:@"model HTTP %ld: %@",
                                             (long)status, [self trimmed:text limit:200]]}];
    }
    return nil;
  }

  id json = payload.length > 0 ? [NSJSONSerialization JSONObjectWithData:payload options:0 error:NULL] : nil;
  NSString *content = nil;
  if ([json isKindOfClass:NSDictionary.class]) {
    NSArray *choices = json[@"choices"];
    if ([choices isKindOfClass:NSArray.class] && choices.count > 0) {
      NSDictionary *first = choices[0];
      id message = first[@"message"];
      if ([message isKindOfClass:NSDictionary.class]) {
        id text = message[@"content"];
        if ([text isKindOfClass:NSString.class]) {
          content = text;
        }
      }
    }
  }
  if (content == nil) {
    if (error) {
      *error = [NSError errorWithDomain:@"DSHEngine"
                                   code:13
                               userInfo:@{NSLocalizedDescriptionKey: @"model reply had no content"}];
    }
    return nil;
  }
  return @{@"content": content};
}

#pragma mark - Action execution

+ (NSDictionary *)executeAction:(NSDictionary *)action
                           base:(NSString *)base
                        session:(NSString *)sessionId
                       elements:(NSArray<NSDictionary *> *)elements
{
  NSString *name = [self stringValue:action[@"action"]];
  if (name.length == 0) {
    return @{@"outcome": @"action field missing"};
  }

  NSError *error = nil;
  NSString *outcome = nil;

  if ([name isEqualToString:@"tap"]) {
    NSString *elementId = [self stringValue:action[@"element"]];
    NSDictionary *chosen = nil;
    for (NSDictionary *item in elements) {
      if ([item[@"id"] isEqualToString:elementId]) {
        chosen = item;
        break;
      }
    }
    if (chosen == nil) {
      return @{@"outcome": [NSString stringWithFormat:@"unknown element %@", elementId]};
    }
    id result = [self call:@"POST"
                      base:base
                      path:[NSString stringWithFormat:@"/session/%@/actions", sessionId]
                      body:[self tapPayloadAtX:[chosen[@"cx"] doubleValue] y:[chosen[@"cy"] doubleValue]]
                   timeout:20
                   error:&error];
    outcome = result != nil
                ? [NSString stringWithFormat:@"tapped %@ %@ at %.0f,%.0f",
                   chosen[@"id"], chosen[@"type"],
                   [chosen[@"cx"] doubleValue], [chosen[@"cy"] doubleValue]]
                : error.localizedDescription;
  } else if ([name isEqualToString:@"swipe"]) {
    double x1 = [self doubleValue:action[@"fromX"]];
    double y1 = [self doubleValue:action[@"fromY"]];
    double x2 = [self doubleValue:action[@"toX"]];
    double y2 = [self doubleValue:action[@"toY"]];
    if (x1 < 0 || y1 < 0 || x2 < 0 || y2 < 0) {
      return @{@"outcome": @"swipe needs fromX/fromY/toX/toY"};
    }
    NSDictionary *payload =
    @{
      @"actions": @[
          @{
            @"type": @"pointer",
            @"id": @"finger1",
            @"parameters": @{@"pointerType": @"touch"},
            @"actions": @[
                @{@"type": @"pointerMove", @"duration": @0, @"x": @(x1), @"y": @(y1)},
                @{@"type": @"pointerDown", @"button": @0},
                @{@"type": @"pointerMove", @"duration": @400, @"x": @(x2), @"y": @(y2)},
                @{@"type": @"pointerUp", @"button": @0},
            ],
          },
      ],
    };
    id result = [self call:@"POST"
                      base:base
                      path:[NSString stringWithFormat:@"/session/%@/actions", sessionId]
                      body:payload
                   timeout:25
                   error:&error];
    outcome = result != nil ? @"swiped" : error.localizedDescription;
  } else if ([name isEqualToString:@"type"]) {
    NSString *text = [self stringValue:action[@"text"]];
    if (text.length == 0) {
      return @{@"outcome": @"type needs text"};
    }
    id result = [self call:@"POST"
                      base:base
                      path:[NSString stringWithFormat:@"/session/%@/wda/keys", sessionId]
                      body:@{@"value": @[text]}
                   timeout:30
                   error:&error];
    outcome = result != nil
                ? [NSString stringWithFormat:@"typed %lu chars", (unsigned long)text.length]
                : error.localizedDescription;
  } else if ([name isEqualToString:@"launch"] || [name isEqualToString:@"activate"]) {
    NSString *bundleId = [self stringValue:action[@"bundle"]];
    if (bundleId.length == 0) {
      return @{@"outcome": @"launch needs bundle"};
    }
    id result = [self call:@"POST"
                      base:base
                      path:[NSString stringWithFormat:@"/session/%@/wda/apps/%@", sessionId, name]
                      body:@{@"bundleId": bundleId}
                   timeout:35
                   error:&error];
    outcome = result != nil ? [NSString stringWithFormat:@"%@ %@ ok", name, bundleId]
                            : error.localizedDescription;
  } else if ([name isEqualToString:@"home"]) {
    id result = [self call:@"POST"
                      base:base
                      path:[NSString stringWithFormat:@"/session/%@/wda/homescreen", sessionId]
                      body:nil
                   timeout:20
                   error:&error];
    outcome = result != nil ? @"pressed home" : error.localizedDescription;
  } else if ([name isEqualToString:@"openurl"]) {
    NSString *url = [self stringValue:action[@"url"]];
    if (url.length == 0) {
      return @{@"outcome": @"openurl needs url"};
    }
    id result = [self call:@"POST"
                      base:base
                      path:[NSString stringWithFormat:@"/session/%@/url", sessionId]
                      body:@{@"url": url}
                   timeout:25
                   error:&error];
    outcome = result != nil ? [NSString stringWithFormat:@"opened %@", url]
                            : error.localizedDescription;
  } else if ([name isEqualToString:@"wait"]) {
    double seconds = [self doubleValue:action[@"seconds"]];
    if (seconds < 0) {
      seconds = 2;
    }
    [NSThread sleepForTimeInterval:MAX(0.2, MIN(seconds, 30))];
    outcome = [NSString stringWithFormat:@"waited %.1fs", seconds];
  } else {
    return @{@"outcome": [NSString stringWithFormat:@"unknown action %@", name]};
  }

  return @{@"outcome": outcome ?: @"failed"};
}

#pragma mark - Goal runner

+ (NSString *)goalSystemPrompt
{
  return
  @"You control an iPad through accessibility actions. You never see screenshots; you receive a list of "
  @"visible elements with stable ids, each with a screen point. Reply with exactly ONE JSON object and nothing else.\n"
  @"Actions:\n"
  @"{\"action\":\"launch\",\"bundle\":\"com.apple.mobilesafari\"}  start an app\n"
  @"{\"action\":\"activate\",\"bundle\":\"...\"}  bring a running app to the front\n"
  @"{\"action\":\"tap\",\"element\":\"e12\"}  tap a visible element from the current snapshot\n"
  @"{\"action\":\"type\",\"text\":\"...\"}  type into the currently focused field\n"
  @"{\"action\":\"swipe\",\"fromX\":600,\"fromY\":900,\"toX\":600,\"toY\":400}  drag\n"
  @"{\"action\":\"openurl\",\"url\":\"https://...\"}  open a URL in the system browser\n"
  @"{\"action\":\"wait\",\"seconds\":2}\n"
  @"{\"action\":\"done\",\"result\":\"...\"}  finish; result must be the factual answer, quoting only text seen in observations\n"
  @"Rules: use only element ids from the NEWEST snapshot; if the thing you need is not visible, swipe or open the right app "
  @"instead of guessing; never invent values; stop with done as soon as the goal is satisfied. "
  @"The observation also has a \"texts:\" line holding the readable text currently on screen; quote from it when the goal asks what the page says.";
}

+ (NSDictionary *)runGoal:(NSString *)goal
                      cfg:(NSDictionary *)cfg
                      job:(NSMutableDictionary *)job
                      log:(void (^)(NSString *))log
{
  NSString *base = [self resolveBaseURL];
  if (base == nil) {
    return @{@"status": @"failed", @"error": @"cannot locate own WDA server"};
  }
  NSError *error = nil;
  NSDictionary *session = [self ensureSessionWithBase:base error:&error];
  NSString *sessionId = session[@"sessionId"];
  if (sessionId == nil) {
    return @{@"status": @"failed", @"error": error.localizedDescription ?: @"session failed"};
  }

  NSInteger budget = [self doubleValue:cfg[@"steps"]];
  if (budget <= 0) {
    budget = 20;
  }
  budget = MIN(MAX(budget, 1), 60);

  NSMutableArray *transcript = [NSMutableArray array];
  NSInteger snapshotIndex = 0;

  for (NSInteger step = 0; step < budget; step++) {
    if ([job[@"stopRequested"] boolValue]) {
      log(@"stopped by request");
      return @{@"status": @"stopped", @"error": @""};
    }

    id source = [self call:@"GET"
                      base:base
                      path:[NSString stringWithFormat:@"/session/%@/source", sessionId]
                      body:nil
                   timeout:20
                   error:&error];
    if (![source isKindOfClass:NSString.class]) {
      log([NSString stringWithFormat:@"source unavailable: %@", error.localizedDescription ?: @""]);
      [NSThread sleepForTimeInterval:1.5];
      continue;
    }

    snapshotIndex++;
    NSString *snapshotId = [NSString stringWithFormat:@"s%ld", (long)snapshotIndex];
    NSArray *elements = [self rankedElementsFromSource:source];
    id activeInfo = [self call:@"GET"
                          base:base
                          path:[NSString stringWithFormat:@"/session/%@/wda/activeAppInfo", sessionId]
                          body:nil
                       timeout:15
                       error:NULL];
    NSString *activeBundle = [activeInfo isKindOfClass:NSDictionary.class] ? (activeInfo[@"bundleId"] ?: @"") : @"";

    NSMutableString *observation = [NSMutableString string];
    [observation appendFormat:@"goal: %@\n", goal];
    [observation appendFormat:@"snapshot=%@ activeApp=%@ sourceChars=%lu elements=%lu\n",
     snapshotId, activeBundle, (unsigned long)[(NSString *)source length], (unsigned long)elements.count];
    [observation appendString:[self describeElements:elements]];
    NSString *texts = [self textsFromSource:source];
    if (texts.length > 0) {
      [observation appendFormat:@"\ntexts: %@\n", texts];
    }
    if (transcript.count > 0) {
      [observation appendString:@"\nrecent actions:\n"];
      NSUInteger start = transcript.count > 6 ? transcript.count - 6 : 0;
      for (NSUInteger i = start; i < transcript.count; i++) {
        NSDictionary *entry = transcript[i];
        [observation appendFormat:@"- %@ -> %@\n", entry[@"action"], entry[@"outcome"]];
      }
    }

    NSDictionary *reply = [self askModel:observation cfg:cfg error:&error];
    NSDictionary *action = nil;
    if (reply != nil) {
      action = [self extractJSONObject:reply[@"content"]];
    }
    if (action == nil) {
      NSString *reason = error.localizedDescription ?: @"reply was not one JSON object";
      log([NSString stringWithFormat:@"step %ld rejected: %@", (long)step + 1, reason]);
      [transcript addObject:@{@"action": @"(invalid reply)", @"outcome": reason}];
      error = nil;
      if (step + 1 >= budget) {
        return @{@"status": @"failed", @"error": reason};
      }
      continue;
    }

    NSString *verb = [self stringValue:action[@"action"]];
    log([NSString stringWithFormat:@"step %ld action=%@", (long)step + 1,
         [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:action options:0 error:NULL]
                               encoding:NSUTF8StringEncoding] ?: verb]);

    if ([verb isEqualToString:@"done"]) {
      NSString *result = [self stringValue:action[@"result"]];
      log([NSString stringWithFormat:@"done: %@", result]);
      return @{@"status": @"succeeded", @"result": result};
    }

    NSDictionary *outcome = [self executeAction:action base:base session:sessionId elements:elements];
    NSString *outcomeText = outcome[@"outcome"] ?: @"";
    log(outcomeText);
    [transcript addObject:@{@"action": verb, @"outcome": outcomeText}];
    [NSThread sleepForTimeInterval:0.6];
  }

  return @{@"status": @"failed", @"error": @"step budget exhausted without done"};
}

@end
