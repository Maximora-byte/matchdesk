#import <UIKit/UIKit.h>
#import <Security/Security.h>
#import "CryptoManager.h"
#ifndef SEED
#import "KeyboardInputField.h"
#endif

#define CHECK(condition) do { if (!(condition)) { [NSException raise:@"CheckFailed" format:@"%s at line %d", #condition, __LINE__]; } } while (0)

@interface Harness : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end

@implementation Harness
#ifndef SEED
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
