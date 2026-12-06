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
                            labels:(nullable id)labels
                         resumeAppId:(nullable NSString *)resumeAppId
              resumeCertificateDigest:(nullable NSString *)resumeCertificateDigest
                            onExit:(void (^)(NSData * _Nullable certificate, NSString * _Nullable appId))onExit
                        completion:(void (^)(void))completion
    NS_SWIFT_NAME(present(from:address:loopbackOnly:streamProfile:openFilesTitle:labels:resumeAppId:resumeCertificateDigest:onExit:completion:));

@end

NS_ASSUME_NONNULL_END
