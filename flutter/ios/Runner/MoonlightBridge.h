#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface MoonlightBridge : NSObject

+ (BOOL)retireLegacyIdentityAtURL:(NSURL *)documents NS_SWIFT_NAME(retireLegacyIdentity(at:));
+ (nullable NSString *)normalizedAddress:(NSString *)input
    NS_SWIFT_NAME(normalizedAddress(_:));
+ (nullable NSError *)presentFrom:(UIViewController *)presenter
                           address:(NSString *)address
                     streamProfile:(nullable NSDictionary<NSString *, NSNumber *> *)streamProfile
                        completion:(void (^)(void))completion
    NS_SWIFT_NAME(present(from:address:streamProfile:completion:));
+ (nullable NSError *)presentFrom:(UIViewController *)presenter
                           address:(NSString *)address
                      loopbackOnly:(BOOL)loopbackOnly
                     streamProfile:(nullable NSDictionary<NSString *, NSNumber *> *)streamProfile
                            onExit:(nullable void (^)(void))onExit
                        completion:(void (^)(void))completion
    NS_SWIFT_NAME(present(from:address:loopbackOnly:streamProfile:onExit:completion:));

@end

NS_ASSUME_NONNULL_END
