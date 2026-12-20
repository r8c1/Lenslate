// Standalone integration fixture. Never linked into the shipping application.
#import <AppKit/AppKit.h>
#import <Sparkle/Sparkle.h>

static void record(NSString *message) {
    NSString *base = NSBundle.mainBundle.bundlePath.stringByDeletingLastPathComponent;
    NSString *log = [base stringByAppendingPathComponent:@"result.log"];
    FILE *file = fopen(log.fileSystemRepresentation, "a");
    if (!file) { perror("Sparkle test log"); exit(2); }
    fprintf(file,"%s\n",message.UTF8String);
    fclose(file);
}

@interface Probe : NSObject <NSApplicationDelegate, SPUUserDriver>
@property(nonatomic,strong) SPUUpdater *updater;
@end

@implementation Probe
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    NSBundle *bundle = NSBundle.mainBundle;
    if (![bundle.bundleIdentifier hasPrefix:@"local.lenslate.SparkleTest."]) exit(2);
    NSString *build = [bundle objectForInfoDictionaryKey:@"CFBundleVersion"];
    record([@"launched " stringByAppendingString:build]);
    if ([build isEqualToString:[NSBundle.mainBundle objectForInfoDictionaryKey:@"ProbeTarget"]]) { [NSApp terminate:nil]; return; }
    self.updater = [[SPUUpdater alloc] initWithHostBundle:bundle applicationBundle:bundle userDriver:self delegate:nil];
    NSError *error = nil;
    if (![self.updater startUpdater:&error]) { record(error.description); exit(2); }
    [self.updater checkForUpdates];
}
- (void)showUpdatePermissionRequest:(SPUUpdatePermissionRequest *)request reply:(void (^)(SUUpdatePermissionResponse *))reply { record(@"unexpected permission"); exit(2); }
- (void)showUserInitiatedUpdateCheckWithCancellation:(void (^)(void))cancel { record(@"checking"); }
- (void)showUpdateFoundWithAppcastItem:(SUAppcastItem *)item state:(SPUUserUpdateState *)state reply:(void (^)(SPUUserUpdateChoice))reply {
    record([@"found " stringByAppendingString:item.versionString]);
    if (![item.versionString isEqualToString:[NSBundle.mainBundle objectForInfoDictionaryKey:@"ProbeTarget"]]) exit(2);
    reply(SPUUserUpdateChoiceInstall);
}
- (void)showUpdateReleaseNotesWithDownloadData:(SPUDownloadData *)data {}
- (void)showUpdateReleaseNotesFailedToDownloadWithError:(NSError *)error { record(error.description); }
- (void)showUpdateNotFoundWithError:(NSError *)error acknowledgement:(void (^)(void))ack { record(@"current"); ack(); [NSApp terminate:nil]; }
- (void)showUpdaterError:(NSError *)error acknowledgement:(void (^)(void))ack {
    record([NSString stringWithFormat:@"error %@ %ld %@", error.domain,(long)error.code,error]);
    ack();
    [NSApp terminate:nil];
}
- (void)showDownloadInitiatedWithCancellation:(void (^)(void))cancel { record(@"downloading"); }
- (void)showDownloadDidReceiveExpectedContentLength:(uint64_t)bytes {}
- (void)showDownloadDidReceiveDataOfLength:(uint64_t)bytes {}
- (void)showDownloadDidStartExtractingUpdate { record(@"extracting"); }
- (void)showExtractionReceivedProgress:(double)progress {}
- (void)showReadyToInstallAndRelaunch:(void (^)(SPUUserUpdateChoice))reply {
    record(@"ready");
    reply(SPUUserUpdateChoiceInstall);
}
- (void)showInstallingUpdateWithApplicationTerminated:(BOOL)terminated retryTerminatingApplication:(void (^)(void))retry { record(@"installing"); }
- (void)showUpdateInstalledAndRelaunched:(BOOL)relaunched acknowledgement:(void (^)(void))ack { ack(); }
- (void)dismissUpdateInstallation {}
@end

int main(void) {
    @autoreleasepool {
        record(@"started");
        NSApplication *app = NSApplication.sharedApplication;
        __attribute__((objc_precise_lifetime)) Probe *probe = [Probe new];
        app.delegate = probe;
        [app run];
    }
    return 0;
}
