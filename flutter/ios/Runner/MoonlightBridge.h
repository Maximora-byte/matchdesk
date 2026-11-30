#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface MoonlightBridge : NSObject

+ (nullable NSString *)normalizedAddress:(NSString *)input
    NS_SWIFT_NAME(normalizedAddress(_:));
+ (nullable NSError *)presentFrom:(UIViewController *)presenter
                           address:(NSString *)address
                        completion:(void (^)(void))completion
    NS_SWIFT_NAME(present(from:address:completion:));
+ (nullable NSError *)presentFrom:(UIViewController *)presenter
                           address:(NSString *)address
                      loopbackOnly:(BOOL)loopbackOnly
                            onExit:(nullable void (^)(void))onExit
                        completion:(void (^)(void))completion
    NS_SWIFT_NAME(present(from:address:loopbackOnly:onExit:completion:));

@end

NS_ASSUME_NONNULL_END
