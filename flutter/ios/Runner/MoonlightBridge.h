#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface MoonlightBridge : NSObject

+ (BOOL)retireLegacyIdentityAtURL:(NSURL *)documents NS_SWIFT_NAME(retireLegacyIdentity(at:));
+ (nullable NSString *)normalizedAddress:(NSString *)input
    NS_SWIFT_NAME(normalizedAddress(_:));
+ (nullable NSError *)presentFrom:(UIViewController *)presenter
                           address:(NSString *)address
                      loopbackOnly:(BOOL)loopbackOnly
                     streamProfile:(nullable NSDictionary<NSString *, NSNumber *> *)streamProfile
                    openFilesTitle:(nullable NSString *)openFilesTitle
                            onExit:(void (^)(NSData * _Nullable certificate))onExit
                        completion:(void (^)(void))completion
    NS_SWIFT_NAME(present(from:address:loopbackOnly:streamProfile:openFilesTitle:onExit:completion:));

@end

NS_ASSUME_NONNULL_END
