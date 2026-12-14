#import <UIKit/UIKit.h>
#import <Security/Security.h>
#import "CryptoManager.h"
#ifndef SEED
#import "KeyboardInputField.h"
#import "MatchDeskServerTrust.h"
#import "MatchDeskDisplay.h"
#endif

#define CHECK(condition) do { if (!(condition)) { [NSException raise:@"CheckFailed" format:@"%s at line %d", #condition, __LINE__]; } } while (0)

@interface Harness : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end

@implementation Harness
#ifndef SEED
- (void)verifyDisplayAndServerPin:(NSData *)pem {
    CGSize size = CGSizeMake(1366, 1024);
    UIEdgeInsets insets = UIEdgeInsetsMake(12, 30, 20, 0);
    CHECK(CGSizeEqualToSize(MatchDeskDisplayPixels(size, insets, 2, 8192, NO), CGSizeMake(2612, 1968)));
    CHECK(CGSizeEqualToSize(MatchDeskDisplayPixels(CGSizeMake(1921, 1081), UIEdgeInsetsZero, 1, 4096, NO),
                             CGSizeMake(1920, 1080)));
    CHECK(CGSizeEqualToSize(MatchDeskDisplayPixels(CGSizeZero, UIEdgeInsetsZero, 1, 4096, NO),
                             CGSizeMake(1280, 720)));

    CGSize portrait = CGSizeMake(390, 844);
    CHECK(CGSizeEqualToSize(MatchDeskDisplayPixels(portrait, UIEdgeInsetsZero, 3, 8192, YES),
                             CGSizeMake(2532, 1170)));
    CHECK(CGSizeEqualToSize(MatchDeskDisplayPixels(portrait, UIEdgeInsetsZero, 3, 8192, NO),
                             CGSizeMake(1170, 2532)));
    CGSize safe = MatchDeskDisplayPixels(portrait, UIEdgeInsetsMake(47, 0, 34, 0), 3, 8192, YES);
    CHECK(CGSizeEqualToSize(safe, CGSizeMake(2250, 1170)));
    CGRect viewport = MatchDeskStreamViewport(CGRectMake(0, 0, 844, 390), UIEdgeInsetsMake(0, 47, 21, 0));
    CHECK(CGRectEqualToRect(viewport, CGRectMake(47, 21, 750, 348)));

    NSData *der = [CryptoManager pemToDer:pem];
    SecCertificateRef leaf = SecCertificateCreateWithData(NULL, (__bridge CFDataRef)der);
    CHECK(leaf != NULL);
    SecPolicyRef policy = SecPolicyCreateBasicX509();
    SecTrustRef trust = NULL;
    CHECK(SecTrustCreateWithCertificates(leaf, policy, &trust) == errSecSuccess);
    CHECK(SecTrustSetNetworkFetchAllowed(trust, false) == errSecSuccess);
    CHECK(MatchDeskServerTrustMatches(trust, der));
    CHECK(!MatchDeskServerTrustMatches(trust, pem));
    CHECK(!MatchDeskServerTrustMatches(trust, nil));
    CHECK(!MatchDeskServerTrustMatches(NULL, der));
    CFRelease(trust);
    CFRelease(policy);
    CFRelease(leaf);
}

- (void)verifyRemoteKeyboardRejectsScribble {
    KeyboardInputField *field = [[KeyboardInputField alloc] initWithFrame:CGRectZero];
    [field matchDeskDisableScribble];
    for (id<UIInteraction> interaction in field.interactions) {
        if ([interaction isKindOfClass:UIScribbleInteraction.class]) {
            UIScribbleInteraction *scribble = (UIScribbleInteraction *)interaction;
            if (scribble.delegate == (id)field) {
                CHECK(![scribble.delegate scribbleInteraction:scribble shouldBeginAtLocation:CGPointZero]);
                return;
            }
        }
    }
    CHECK(NO);
}
#endif

- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)opts {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *docs = [fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *key = [docs URLByAppendingPathComponent:@"client.key"];
    NSURL *p12 = [docs URLByAppendingPathComponent:@"client.p12"];
    NSURL *crt = [docs URLByAppendingPathComponent:@"client.crt"];
    NSURL *report = [[fm URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask].firstObject URLByAppendingPathComponent:@"verification.txt"];
    NSString *stage = NSProcessInfo.processInfo.arguments.lastObject;
    NSString *message = @"PASS";
    @try {
#ifdef SEED
        [CryptoManager generateKeyPairUsingSSL];
        CHECK([NSData dataWithContentsOfURL:key].length > 0);
        CHECK([NSData dataWithContentsOfURL:p12].length > 0);
        CHECK([NSData dataWithContentsOfURL:crt].length > 0);
#else
        [self verifyRemoteKeyboardRejectsScribble];
        NSData *oldCert = [NSData dataWithContentsOfURL:crt];
        CHECK(oldCert.length > 0);
        NSData *userFile = [@"unrelated user file" dataUsingEncoding:NSUTF8StringEncoding];
        if ([stage isEqualToString:@"collision"]) {
            CHECK([userFile writeToURL:key atomically:YES]);
        }
        CHECK([CryptoManager retireLegacyIdentityAtURL:docs]);
        CHECK(![fm fileExistsAtPath:p12.path]);
        if ([stage isEqualToString:@"collision"]) {
            CHECK([[NSData dataWithContentsOfURL:key] isEqual:userFile]);
        } else {
            CHECK(![fm fileExistsAtPath:key.path]);
        }
        CHECK([[NSData dataWithContentsOfURL:crt] isEqual:oldCert]);
        if (![CryptoManager prepareIdentity]) {
            NSDictionary *probe = @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
                (__bridge id)kSecAttrAccount:@"simulator-entitlement-probe", (__bridge id)kSecValueData:userFile};
            OSStatus probeStatus = SecItemAdd((__bridge CFDictionaryRef)probe, NULL);
            [NSException raise:@"IdentityFailure" format:@"prepareIdentity failed; Keychain probe status %d", (int)probeStatus];
        }
        NSData *freshCert = [CryptoManager readCertFromFile];
        CHECK(freshCert.length && ![freshCert isEqual:oldCert]);
        [self verifyDisplayAndServerPin:freshCert];
        CHECK([CryptoManager readKeyFromFile].length && [CryptoManager readP12FromFile].length);
        CHECK(![fm fileExistsAtPath:p12.path]);
        NSDictionary *query = @{
            (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
            (__bridge id)kSecAttrService: @"RustDesk.Moonlight.Pairing",
            (__bridge id)kSecAttrAccount: @"client-identity",
            (__bridge id)kSecReturnAttributes: @YES
        };
        CFTypeRef item = NULL;
        CHECK(SecItemCopyMatching((__bridge CFDictionaryRef)query, &item) == errSecSuccess);
        NSDictionary *attrs = CFBridgingRelease(item);
        CHECK([attrs[(__bridge id)kSecAttrAccessible] isEqual:(__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly]);
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        if ([stage isEqualToString:@"restart"]) {
            CHECK([[defaults dataForKey:@"previousPublicCert"] isEqual:freshCert]);
        } else {
            [defaults setObject:freshCert forKey:@"previousPublicCert"];
            [defaults synchronize];
        }
#endif
    } @catch (NSException *exception) {
        message = exception.reason;
    }
    [message writeToURL:report atomically:YES encoding:NSUTF8StringEncoding error:nil];
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(Harness.class)); }
}
