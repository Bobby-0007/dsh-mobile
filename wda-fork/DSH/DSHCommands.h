/**
 * DSHAgent: on-device task executor embedded into WebDriverAgent.
 * Provides /dsh/* routes used by the DSH iPad app.
 */

#import <Foundation/Foundation.h>

#import <WebDriverAgentLib/FBCommandHandler.h>

NS_ASSUME_NONNULL_BEGIN

@interface DSHCommands : NSObject <FBCommandHandler>

@end

NS_ASSUME_NONNULL_END
