// Test-only entry point for both disposable copies. Never run PalStats startup code.
#import <Cocoa/Cocoa.h>
#import <Sparkle/Sparkle.h>

@interface FixtureDriver : NSObject <SPUUserDriver>
@end

@implementation FixtureDriver
- (void)showUpdateFoundWithAppcastItem:(SUAppcastItem *)item state:(SPUUserUpdateState *)state reply:(void (^)(SPUUserUpdateChoice))reply {
    if (![item.versionString isEqualToString:@"2"]) exit(1);
    NSLog(@"Sparkle found build 2; downloading");
    reply(SPUUserUpdateChoiceInstall);
}
- (void)showReadyToInstallAndRelaunch:(void (^)(SPUUserUpdateChoice))reply {
    NSLog(@"Sparkle ready to install and relaunch");
    reply(SPUUserUpdateChoiceInstall);
}
- (void)showUpdatePermissionRequest:(SPUUpdatePermissionRequest *)request reply:(void (^)(SUUpdatePermissionResponse *))reply {
    NSLog(@"Unexpected permission request");
    exit(1);
}
- (void)showUpdaterError:(NSError *)error acknowledgement:(void (^)(void))ack {
    NSLog(@"Sparkle failed: %@ %@", error, error.userInfo);
    exit(1);
}
- (void)showUpdateNotFoundWithError:(NSError *)error acknowledgement:(void (^)(void))ack {
    [self showUpdaterError:error acknowledgement:ack];
}
- (void)showUpdateInstalledAndRelaunched:(BOOL)relaunched acknowledgement:(void (^)(void))ack { ack(); }
- (void)showUserInitiatedUpdateCheckWithCancellation:(void (^)(void))cancel {}
- (void)showUpdateReleaseNotesWithDownloadData:(SPUDownloadData *)data {}
- (void)showUpdateReleaseNotesFailedToDownloadWithError:(NSError *)error {}
- (void)showDownloadInitiatedWithCancellation:(void (^)(void))cancel {}
- (void)showDownloadDidReceiveExpectedContentLength:(uint64_t)length {}
- (void)showDownloadDidReceiveDataOfLength:(uint64_t)length {}
- (void)showDownloadDidStartExtractingUpdate {}
- (void)showExtractionReceivedProgress:(double)progress {}
- (void)showInstallingUpdateWithApplicationTerminated:(BOOL)terminated retryTerminatingApplication:(void (^)(void))retry {}
- (void)dismissUpdateInstallation {}
@end

int main(void) {
    @autoreleasepool {
        NSBundle *app = NSBundle.mainBundle;
        if (![app.bundleIdentifier hasPrefix:@"test.palstats.sparkle."]) return 1;
        NSString *version = app.infoDictionary[@"CFBundleVersion"];
        if ([version isEqualToString:@"2"]) {
            NSURL *receipt = [app.bundleURL.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"relaunched"];
            return [app.bundleIdentifier writeToURL:receipt atomically:YES encoding:NSUTF8StringEncoding error:nil] ? 0 : 1;
        }
        if (![version isEqualToString:@"1"]) return 1;
        [NSApplication sharedApplication];
        FixtureDriver *driver = [FixtureDriver new];
        __attribute__((objc_precise_lifetime)) SPUUpdater *updater = [[SPUUpdater alloc]
            initWithHostBundle:app applicationBundle:app userDriver:driver delegate:nil];
        NSError *error = nil;
        if (![updater startUpdater:&error]) {
            NSLog(@"Sparkle startup failed: %@", error);
            return 1;
        }
        [updater checkForUpdates];
        [NSApp run];
        return 0;
    }
}
