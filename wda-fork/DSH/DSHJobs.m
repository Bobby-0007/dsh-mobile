#import "DSHJobs.h"

#import "DSHEngine.h"

static NSString *DSHNewJobId(void)
{
  NSUUID *uuid = [NSUUID UUID];
  return [[uuid.UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""] lowercaseString];
}

@interface DSHJobs (Internal)
+ (instancetype)shared;
- (void)drain;
- (void)appendStepTo:(NSMutableDictionary *)job text:(NSString *)text;
@end

@interface DSHJobs ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableDictionary *> *store;
@property (nonatomic, strong) NSMutableArray<NSString *> *order;
@property (nonatomic, strong) dispatch_queue_t worker;
@property (atomic, assign) BOOL busy;
@end

@implementation DSHJobs

+ (instancetype)shared
{
  static DSHJobs *shared;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    shared = [DSHJobs new];
    shared.store = [NSMutableDictionary dictionary];
    shared.order = [NSMutableArray array];
    shared.worker = dispatch_queue_create("com.dsh.agent.jobs", DISPATCH_QUEUE_SERIAL);
  });
  return shared;
}

+ (NSString *)submit:(NSDictionary *)payload error:(NSString **)errorMessage
{
  if (![payload isKindOfClass:NSDictionary.class]) {
    if (errorMessage) {
      *errorMessage = @"payload must be a JSON object";
    }
    return nil;
  }

  id goalValue = payload[@"goal"];
  NSDictionary *cfg = [payload[@"cfg"] isKindOfClass:NSDictionary.class] ? payload[@"cfg"] : @{};
  id scriptValue = cfg[@"script"];

  if (goalValue != nil && ![goalValue isKindOfClass:NSString.class]) {
    if (errorMessage) {
      *errorMessage = @"goal must be a string";
    }
    return nil;
  }
  if (scriptValue != nil && ![scriptValue isKindOfClass:NSArray.class]) {
    if (errorMessage) {
      *errorMessage = @"cfg.script must be an array of strings";
    }
    return nil;
  }

  NSString *jobId = DSHNewJobId();
  NSMutableDictionary *job = [@{
    @"id": jobId,
    @"goal": goalValue ?: @"",
    @"cfg": cfg,
    @"status": @"queued",
    @"steps": [NSMutableArray array],
    @"result": [NSNull null],
    @"error": @"",
    @"createdAt": @([[NSDate date] timeIntervalSince1970]),
    @"stopRequested": @NO,
  } mutableCopy];

  DSHJobs *manager = [DSHJobs shared];
  @synchronized(manager) {
    manager.store[jobId] = job;
    [manager.order insertObject:jobId atIndex:0];
  }

  [manager drain];
  return jobId;
}

- (void)appendStepTo:(NSMutableDictionary *)job text:(NSString *)text
{
  if (text.length == 0) {
    return;
  }
  @synchronized(self) {
    NSMutableArray *steps = job[@"steps"];
    if (steps.count >= 800) {
      [steps removeObjectAtIndex:0];
    }
    [steps addObject:@{@"at": @([[NSDate date] timeIntervalSince1970]), @"text": text}];
  }
}

+ (NSDictionary *)snapshot:(NSString *)jobId
{
  DSHJobs *manager = [DSHJobs shared];
  @synchronized(manager) {
    NSMutableDictionary *job = manager.store[jobId];
    return job != nil ? [job copy] : nil;
  }
}

+ (NSArray<NSDictionary *> *)list
{
  DSHJobs *manager = [DSHJobs shared];
  NSMutableArray *result = [NSMutableArray array];
  @synchronized(manager) {
    for (NSString *jobId in manager.order) {
      NSMutableDictionary *job = manager.store[jobId];
      if (job == nil) {
        continue;
      }
      [result addObject:@{
        @"id": jobId,
        @"goal": job[@"goal"] ?: @"",
        @"status": job[@"status"] ?: @"",
        @"createdAt": job[@"createdAt"] ?: @0,
        @"stepCount": @([job[@"steps"] count]),
      }];
    }
  }
  return result;
}

+ (BOOL)stop:(NSString *)jobId
{
  DSHJobs *manager = [DSHJobs shared];
  @synchronized(manager) {
    NSMutableDictionary *job = manager.store[jobId];
    if (job == nil) {
      return NO;
    }
    job[@"stopRequested"] = @YES;
    if ([job[@"status"] isEqualToString:@"queued"]) {
      job[@"status"] = @"stopped";
    }
    return YES;
  }
}

#pragma mark - worker

- (void)drain
{
  dispatch_async(self.worker, ^{
    while (YES) {
      NSMutableDictionary *job = nil;
      NSString *jobId = nil;
      @synchronized(self) {
        for (NSString *candidate in [self.order reverseObjectEnumerator]) {
          NSMutableDictionary *item = self.store[candidate];
          if (item != nil && [item[@"status"] isEqualToString:@"queued"]) {
            job = item;
            jobId = candidate;
            break;
          }
        }
      }
      if (job == nil) {
        return;
      }

      @synchronized(self) {
        job[@"status"] = @"running";
        job[@"startedAt"] = @([[NSDate date] timeIntervalSince1970]);
      }

      __weak typeof(self) weakSelf = self;
      void (^logBlock)(NSString *) = ^(NSString *text) {
        [weakSelf appendStepTo:job text:text];
      };

      NSDictionary *outcome = nil;
      @try {
        NSArray *script = job[@"cfg"][@"script"];
        if ([script isKindOfClass:NSArray.class] && script.count > 0) {
          logBlock(@"mode=script");
          outcome = [DSHEngine runScript:script job:job log:logBlock];
        } else {
          logBlock(@"mode=goal");
          outcome = [DSHEngine runGoal:(job[@"goal"] ?: @"") cfg:job[@"cfg"] job:job log:logBlock];
        }
      } @catch (NSException *exception) {
        outcome = @{@"status": @"failed",
                    @"error": [NSString stringWithFormat:@"exception %@: %@",
                               exception.name, exception.reason ?: @""]};
        logBlock([NSString stringWithFormat:@"exception %@", exception.reason ?: @""]);
      }

      @synchronized(self) {
        NSString *status = outcome[@"status"] ?: @"failed";
        if ([job[@"stopRequested"] boolValue] && ![status isEqualToString:@"succeeded"]) {
          status = @"stopped";
        }
        job[@"status"] = status;
        job[@"result"] = outcome[@"result"] ?: [NSNull null];
        job[@"error"] = outcome[@"error"] ?: @"";
        job[@"finishedAt"] = @([[NSDate date] timeIntervalSince1970]);
      }

      NSString *base = [DSHEngine resolveBaseURL];
      if (base != nil) {
        [DSHEngine activateSelfWithBase:base];
      }
      (void)jobId;
    }
  });
}

@end
