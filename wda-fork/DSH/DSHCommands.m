/**
 * DSHAgent: on-device task executor embedded into WebDriverAgent.
 */

#import "DSHCommands.h"

#import <UIKit/UIKit.h>

#import "FBRoute.h"
#import "FBRouteRequest.h"
#import "FBResponseJSONPayload.h"

static NSString *const DSHProtocolVersion = @"1";

@implementation DSHCommands

#pragma mark - <FBCommandHandler>

+ (NSArray *)routes
{
  return
  @[
    [[FBRoute GET:@"/dsh/ping"].withoutSession respondWithTarget:self action:@selector(handlePing:)],
    [[FBRoute POST:@"/dsh/echo"].withoutSession respondWithTarget:self action:@selector(handleEcho:)],
  ];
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
  return [[FBResponseJSONPayload alloc] initWithDictionary:payload
                                            httpStatusCode:kHTTPStatusCodeOK];
}

+ (id<FBResponsePayload>)handleEcho:(FBRouteRequest *)request
{
  NSDictionary *payload = @{
    @"ok": @YES,
    @"echo": request.arguments ?: @{},
    @"path": request.URL.path ?: @"",
    @"query": request.parameters ?: @{},
  };
  return [[FBResponseJSONPayload alloc] initWithDictionary:payload
                                            httpStatusCode:kHTTPStatusCodeOK];
}

@end
