/**
 * DSHAgent: on-device task executor embedded into WebDriverAgent.
 */

#import "DSHCommands.h"

#import <UIKit/UIKit.h>

#import "DSHJobs.h"
#import "FBRoute.h"
#import "FBRouteRequest.h"
#import "FBResponseJSONPayload.h"

static NSString *const DSHProtocolVersion = @"2";

@implementation DSHCommands

#pragma mark - <FBCommandHandler>

+ (NSArray *)routes
{
  return
  @[
    [[FBRoute GET:@"/dsh/ping"].withoutSession respondWithTarget:self action:@selector(handlePing:)],
    [[FBRoute POST:@"/dsh/echo"].withoutSession respondWithTarget:self action:@selector(handleEcho:)],
    [[FBRoute POST:@"/dsh/jobs"].withoutSession respondWithTarget:self action:@selector(handleCreateJob:)],
    [[FBRoute GET:@"/dsh/jobs"].withoutSession respondWithTarget:self action:@selector(handleListJobs:)],
    [[FBRoute GET:@"/dsh/jobs/:jobId"].withoutSession respondWithTarget:self action:@selector(handleGetJob:)],
    [[FBRoute POST:@"/dsh/jobs/:jobId/stop"].withoutSession respondWithTarget:self action:@selector(handleStopJob:)],
  ];
}

#pragma mark - Helpers

+ (id<FBResponsePayload>)json:(NSDictionary *)payload status:(NSInteger)status
{
  return [[FBResponseJSONPayload alloc] initWithDictionary:payload
                                            httpStatusCode:(NSUInteger)status];
}

+ (id<FBResponsePayload>)badRequest:(NSString *)message
{
  return [self json:@{@"error": @"bad_request", @"message": message ?: @""} status:400];
}

#pragma mark - Commands

+ (id<FBResponsePayload>)handlePing:(FBRouteRequest *)request
{
  UIDevice *device = UIDevice.currentDevice;
  NSDictionary *payload =
  @{
    @"ok": @YES,
    @"agent": @"dsh",
    @"protocol": DSHProtocolVersion,
    @"build": [NSString stringWithFormat:@"%s %s", __DATE__, __TIME__],
    @"wdaVersion": @"16.15.3",
    @"device": @{
        @"name": device.name ?: @"",
        @"model": device.model ?: @"",
        @"systemName": device.systemName ?: @"",
        @"systemVersion": device.systemVersion ?: @"",
    },
    @"uptimeSeconds": @(NSProcessInfo.processInfo.systemUptime),
  };
  return [self json:payload status:200];
}

+ (id<FBResponsePayload>)handleEcho:(FBRouteRequest *)request
{
  NSDictionary *payload = @{
    @"ok": @YES,
    @"echo": request.arguments ?: @{},
    @"path": request.URL.path ?: @"",
    @"query": request.parameters ?: @{},
  };
  return [self json:payload status:200];
}

+ (id<FBResponsePayload>)handleCreateJob:(FBRouteRequest *)request
{
  NSDictionary *arguments = [request.arguments isKindOfClass:NSDictionary.class] ? request.arguments : @{};
  NSString *errorMessage = nil;
  NSString *jobId = [DSHJobs submit:arguments error:&errorMessage];
  if (jobId == nil) {
    return [self badRequest:errorMessage];
  }
  return [self json:@{@"id": jobId, @"status": @"queued"} status:202];
}

+ (id<FBResponsePayload>)handleListJobs:(FBRouteRequest *)request
{
  return [self json:@{@"jobs": [DSHJobs list]} status:200];
}

+ (id<FBResponsePayload>)handleGetJob:(FBRouteRequest *)request
{
  NSString *jobId = request.arguments[@"jobId"];
  NSDictionary *job = jobId != nil ? [DSHJobs snapshot:jobId] : nil;
  if (job == nil) {
    return [self json:@{@"error": @"unknown_job", @"id": jobId ?: @""} status:404];
  }
  NSMutableDictionary *safe = [job mutableCopy];
  [safe removeObjectForKey:@"cfg"];
  [safe removeObjectForKey:@"stopRequested"];
  return [self json:safe status:200];
}

+ (id<FBResponsePayload>)handleStopJob:(FBRouteRequest *)request
{
  NSString *jobId = request.arguments[@"jobId"];
  if (jobId == nil || ![DSHJobs stop:jobId]) {
    return [self json:@{@"error": @"unknown_job", @"id": jobId ?: @""} status:404];
  }
  return [self json:@{@"id": jobId, @"status": @"stopping"} status:200];
}

@end
