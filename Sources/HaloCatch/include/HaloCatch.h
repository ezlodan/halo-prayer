#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Runs `block` and returns NO, with the reason, if it raised an Objective-C exception instead of
/// letting the exception end the app. Swift can't catch these itself: AVFoundation raises them,
/// for example when a sound is started just as the Mac goes to sleep or the output device changes.
BOOL HaloTry(NS_NOESCAPE void (^block)(void), NSString * _Nullable * _Nullable reason);

NS_ASSUME_NONNULL_END
