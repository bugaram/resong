#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^DiscordPresenceCompletion)(NSString *_Nullable errorCode);

// Called on the main thread. Only status and fixed application error codes leave the bridge.
@interface DiscordPresenceBridge : NSObject
@property(nonatomic, readonly) NSString *status;
- (void)authorize:(DiscordPresenceCompletion)completion NS_SWIFT_NAME(authorize(_:));
- (void)setActivityWithTitle:(NSString *)title
                      artist:(NSString *)artist
                  completion:(DiscordPresenceCompletion)completion
    NS_SWIFT_NAME(setActivity(title:artist:completion:));
- (nullable NSString *)clearActivity;
- (void)disconnect:(DiscordPresenceCompletion)completion NS_SWIFT_NAME(disconnect(_:));
@end

NS_ASSUME_NONNULL_END
