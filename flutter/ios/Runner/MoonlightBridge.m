#import "MoonlightBridge.h"
#import "CryptoManager.h"
#import "MainFrameViewController.h"
#import <AVFoundation/AVFoundation.h>
#import <dispatch/dispatch.h>

#define SDL_MAIN_HANDLED
#import <SDL_main.h>

#include <arpa/inet.h>

static NSString * const MatchDeskStreamLabelsKey = @"MatchDeskStreamLabels";

@implementation MoonlightBridge

+ (BOOL)retireLegacyIdentityAtURL:(NSURL *)documents {
    return [CryptoManager retireLegacyIdentityAtURL:documents];
}

+ (NSString *)normalizedAddress:(NSString *)input {
    NSString *address = [input stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (address.length == 0 || address.length > 255) {
        return nil;
    }

    NSString *host = address;
    NSString *port = nil;
    BOOL ipv6 = NO;
    if ([address hasPrefix:@"["]) {
        NSUInteger closing = [address rangeOfString:@"]"].location;
        if (closing == NSNotFound) {
            return nil;
        }
        host = [address substringWithRange:NSMakeRange(1, closing - 1)];
        NSString *suffix = [address substringFromIndex:closing + 1];
        if (suffix.length > 0) {
            if (![suffix hasPrefix:@":"]) {
                return nil;
            }
            port = [suffix substringFromIndex:1];
        }
        ipv6 = YES;
    } else {
        NSArray<NSString *> *parts = [address componentsSeparatedByString:@":"];
        if (parts.count == 2) {
            host = parts.firstObject;
            port = parts.lastObject;
        } else {
            ipv6 = parts.count > 2;
        }
    }

    if (port != nil) {
        NSCharacterSet *nonDigits = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet];
        if (port.length == 0 || port.length > 5 || [port rangeOfCharacterFromSet:nonDigits].location != NSNotFound ||
            port.integerValue < 1 || port.integerValue > 65535) {
            return nil;
        }
    }

    if (ipv6) {
        if ([host rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) {
            return nil;
        }
        struct in6_addr parsed;
        if (inet_pton(AF_INET6, host.UTF8String, &parsed) != 1) {
            return nil;
        }
        return port == nil ? [NSString stringWithFormat:@"[%@]", host]
                           : [NSString stringWithFormat:@"[%@]:%@", host, port];
    }

    NSCharacterSet *invalidHostCharacters = [[NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-."] invertedSet];
    if (host.length == 0 || [host rangeOfCharacterFromSet:invalidHostCharacters].location != NSNotFound) {
        return nil;
    }
    NSString *labels = [host hasSuffix:@"."] ? [host substringToIndex:host.length - 1] : host;
    for (NSString *label in [labels componentsSeparatedByString:@"."]) {
        if (label.length == 0 || label.length > 63 || [label hasPrefix:@"-"] || [label hasSuffix:@"-"]) {
            return nil;
        }
    }
    struct in_addr parsedIPv4;
    BOOL isIPv4 = inet_pton(AF_INET, labels.UTF8String, &parsedIPv4) == 1;
    if (!isIPv4 && [labels containsString:@"."] && ![labels.lowercaseString hasSuffix:@".local"]) {
        return nil;
    }
    return port == nil ? labels : [NSString stringWithFormat:@"%@:%@", labels, port];
}

+ (NSError *)presentFrom:(UIViewController *)presenter address:(NSString *)address loopbackOnly:(BOOL)loopbackOnly
           streamProfile:(NSDictionary<NSString *, NSNumber *> *)streamProfile
          openFilesTitle:(NSString *)openFilesTitle
                  labels:(id)labels
                resumeAppId:(NSString *)resumeAppId
     resumeCertificateDigest:(NSString *)resumeCertificateDigest
                  onExit:(void (^)(NSData *certificate, NSString *appId))onExit completion:(void (^)(void))completion {
    if (loopbackOnly && ![address isEqualToString:@"127.0.0.1:47989"] && ![address isEqualToString:@"127.0.0.1"]) {
        return [self errorWithMessage:@"The Tailnet forwarder did not provide the expected loopback endpoint."];
    }
    if (presenter.viewIfLoaded.window == nil || presenter.presentedViewController != nil || presenter.isBeingDismissed) {
        return [self errorWithMessage:@"Close the current window or dialog and try opening Moonlight again."];
    }
    NSString *storyboardName = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad ? @"iPad" : @"iPhone";
    if ([NSBundle.mainBundle URLForResource:storyboardName withExtension:@"storyboardc"] == nil) {
        return [self errorWithMessage:@"The embedded Moonlight storyboard is missing."];
    }

    if (![CryptoManager prepareIdentity]) {
        return [self errorWithMessage:@"Moonlight could not access its pairing identity. Unlock the device and try again."];
    }

    // MatchDesk uses Swift's @main, so Moonlight's main.m never marks SDL ready.
    static dispatch_once_t sdlReadyOnce;
    dispatch_once(&sdlReadyOnce, ^{
        SDL_SetMainReady();
    });

    UIStoryboard *storyboard = [UIStoryboard storyboardWithName:storyboardName bundle:NSBundle.mainBundle];
    UIViewController *root = [storyboard instantiateInitialViewController];
    if (![root isKindOfClass:SWRevealViewController.class]) {
        return [self errorWithMessage:@"The embedded Moonlight interface could not be loaded."];
    }
    SWRevealViewController *reveal = (SWRevealViewController *)root;
    [reveal loadViewIfNeeded];
    if (![reveal.frontViewController isKindOfClass:UINavigationController.class]) {
        return [self errorWithMessage:@"The embedded Moonlight navigation could not be loaded."];
    }
    UINavigationController *navigation = (UINavigationController *)reveal.frontViewController;
    if (![navigation.topViewController isKindOfClass:MainFrameViewController.class]) {
        return [self errorWithMessage:@"The embedded Moonlight host picker could not be loaded."];
    }
    MainFrameViewController *hostPicker = (MainFrameViewController *)navigation.topViewController;
    [self storeStreamLabels:labels];
    AVAudioSession *audioSession = AVAudioSession.sharedInstance;
    NSString *audioCategory = audioSession.category;
    NSString *audioMode = audioSession.mode;
    AVAudioSessionCategoryOptions audioOptions = audioSession.categoryOptions;
    hostPicker.matchDeskOpenFilesTitle = openFilesTitle;
    hostPicker.matchDeskResumeAppId = resumeAppId;
    hostPicker.matchDeskResumeCertificateDigest = resumeCertificateDigest;
    __weak MainFrameViewController *weakHostPicker = hostPicker;
    __weak SWRevealViewController *weakReveal = reveal;
    hostPicker.embeddedExitHandler = ^{
        NSData *certificate = weakHostPicker.matchDeskOpenFilesCertificate;
        NSString *appId = weakHostPicker.matchDeskOpenFilesAppId;
        void (^finishExit)(void) = ^{
            [NSUserDefaults.standardUserDefaults removeObjectForKey:MatchDeskStreamLabelsKey];
            if (![audioSession.category isEqualToString:audioCategory] ||
                ![audioSession.mode isEqualToString:audioMode] || audioSession.categoryOptions != audioOptions) {
                NSError *error = nil;
                if (![audioSession setCategory:audioCategory mode:audioMode options:audioOptions error:&error]) {
                    NSLog(@"Moonlight could not restore RustDesk audio: %@", error);
                }
            }
            onExit(certificate, appId);
        };
        UIViewController *currentPresenter = weakReveal.presentingViewController;
        if (currentPresenter == nil) {
            finishExit();
        } else {
            [currentPresenter dismissViewControllerAnimated:YES completion:finishExit];
        }
    };
    [hostPicker openEmbeddedHostWhenVisible:address loopbackOnly:loopbackOnly streamProfile:streamProfile];
    reveal.modalPresentationStyle = UIModalPresentationFullScreen;
    [presenter presentViewController:reveal animated:YES completion:completion];
    return nil;
}

+ (void)storeStreamLabels:(id)labels {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if ([labels isKindOfClass:NSDictionary.class]) {
        NSDictionary *dictionary = labels;
        for (id key in dictionary) {
            if (![key isKindOfClass:NSString.class] || ![dictionary[key] isKindOfClass:NSString.class]) {
                [defaults removeObjectForKey:MatchDeskStreamLabelsKey];
                return;
            }
        }
        [defaults setObject:dictionary forKey:MatchDeskStreamLabelsKey];
        return;
    }
    [defaults removeObjectForKey:MatchDeskStreamLabelsKey];
}

+ (NSError *)errorWithMessage:(NSString *)message {
    return [NSError errorWithDomain:@"RustDesk.Moonlight" code:2 userInfo:@{NSLocalizedDescriptionKey: message}];
}

@end
