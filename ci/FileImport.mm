// Runs in the Godot target. The picker is opened only in response to an in-app tap.
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <CommonCrypto/CommonDigest.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static NSURL *PackDocument(NSString *leaf) {
    NSURL *folder = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory
                                                        inDomains:NSUserDomainMask].firstObject;
    return [folder URLByAppendingPathComponent:leaf];
}

static void PickerState(NSString *value) {
    [value writeToURL:PackDocument(@".pack-import.state") atomically:YES
             encoding:NSUTF8StringEncoding error:NULL];
}

// Process a local file in bounded chunks. A cancelled or damaged replacement never
// overwrites an existing good import. The PCK stays in the app's private container.
static NSString *CopySelectedPackage(NSURL *source) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *temporary = PackDocument(@".pack-import.part");
    NSDictionary *config = NSBundle.mainBundle.infoDictionary;
    NSNumber *expectedBytes = config[@"PackSize"];
    NSString *expectedHash = config[@"PackSHA256"];
    NSString *filename = config[@"PackFilename"];
    if (![expectedBytes isKindOfClass:NSNumber.class] || ![expectedHash isKindOfClass:NSString.class] ||
        ![filename isKindOfClass:NSString.class] || !filename.length ||
        ![filename.lastPathComponent isEqualToString:filename] || ![filename.pathExtension.lowercaseString isEqualToString:@"pck"] ||
        expectedHash.length != 64 || expectedBytes.longLongValue <= 0) return @"wrong";
    const unsigned long long expectedLength = expectedBytes.unsignedLongLongValue;
    NSURL *target = PackDocument(filename);
    NSNumber *size = nil, *regular = nil;
    if (![source getResourceValue:&regular forKey:NSURLIsRegularFileKey error:NULL] ||
        !regular.boolValue || ![source getResourceValue:&size forKey:NSURLFileSizeKey error:NULL])
        return @"read";
    if (size.unsignedLongLongValue != expectedLength) return @"wrong";
    [fm removeItemAtURL:temporary error:NULL];
    NSNumber *space = nil;
    [temporary.URLByDeletingLastPathComponent getResourceValue:&space
                             forKey:NSURLVolumeAvailableCapacityForImportantUsageKey error:NULL];
    if (space && space.unsignedLongLongValue < expectedLength + 256ULL*1024*1024) return @"space";
    FILE *input = fopen(source.fileSystemRepresentation, "rb");
    if (!input) return @"read";
    FILE *output = fopen(temporary.fileSystemRepresentation, "wb");
    if (!output) { fclose(input); return @"write"; }
    [temporary setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:NULL];
    const size_t chunk = 4U << 20;
    void *bytes = malloc(chunk);
    CC_SHA256_CTX context;
    CC_SHA256_Init(&context);
    unsigned long long count = 0;
    int last = -1;
    NSString *issue = bytes ? nil : @"write";
    while (!issue && count < expectedLength) {
        size_t n = fread(bytes, 1, chunk, input);
        if (!n) {issue = @"read"; break;}
        if (fwrite(bytes, 1, n, output) != n) {issue = @"write"; break;}
        CC_SHA256_Update(&context, bytes, (CC_LONG)n);
        count += n;
        int pct = (int)(count * 100 / expectedLength);
        if (pct != last) {
            last = pct;
            PickerState([NSString stringWithFormat:@"copy:%d",pct]);
        }
    }
    free(bytes);
    if (!issue && (count != expectedLength || fgetc(input) != EOF || ferror(input))) issue = @"wrong";
    fclose(input);
    if (fflush(output) != 0 || fsync(fileno(output)) != 0) issue = @"write";
    if (fclose(output) != 0) issue = @"write";
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &context);
    NSMutableString *hash = [NSMutableString string];
    for (unsigned int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hash appendFormat:@"%02x", digest[i]];
    if (!issue && ![hash isEqualToString:expectedHash]) issue = @"wrong";
    if (!issue && rename(temporary.fileSystemRepresentation, target.fileSystemRepresentation) != 0)
        issue = @"write";
    if (issue) [fm removeItemAtURL:temporary error:NULL];
    return issue ?: @"ready";
}

@interface PackImportController : NSObject <UIDocumentPickerDelegate>
@property(nonatomic,assign) BOOL busy;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) UIDocumentPickerViewController *activePicker;
@property(nonatomic,assign) NSUInteger missingWindowTicks;
@end

@implementation PackImportController
+ (void)load {
    dispatch_async(dispatch_get_main_queue(), ^{
        static PackImportController *bridge;
        bridge = [PackImportController new];
        for (NSString *name in @[@".pack-import.part", @".pack-import.request", @".pack-import.state"]) {
            [NSFileManager.defaultManager removeItemAtURL:PackDocument(name) error:NULL];
        }
        bridge.timer = [NSTimer scheduledTimerWithTimeInterval:0.35 target:bridge
                                                      selector:@selector(checkRequest:) userInfo:nil repeats:YES];
    });
}
- (void)checkRequest:(NSTimer *)timer {
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    if (self.activePicker) {
        if (self.activePicker.viewIfLoaded.window) self.missingWindowTicks = 0;
        else if (++self.missingWindowTicks > 14) {
            self.activePicker = nil;
            self.busy = NO;
            PickerState(@"again");
        }
    }
    if (self.busy) return;
    NSURL *url = PackDocument(@".pack-import.request");
    NSString *request = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL];
    if (!request.length) return;
    [NSFileManager.defaultManager removeItemAtURL:url error:NULL];
    if ([request isEqualToString:@"start"]) {[timer invalidate];self.timer=nil;return;}
    if (![request isEqualToString:@"pick"]) return;
    UIViewController *root = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState != UISceneActivationStateForegroundActive ||
            ![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows)
            if (window.isKeyWindow) {root = window.rootViewController;break;}
        if (root) break;
    }
    if (!root) {
        for (UIWindow *w in UIApplication.sharedApplication.windows)
            if (w.isKeyWindow) {root=w.rootViewController; break;}
    }
    if (!root || root.presentedViewController) {PickerState(@"again"); return;}
    self.busy = YES;
    PickerState(@"picker");
    UTType *pack = [UTType typeWithFilenameExtension:@"pck" conformingToType:UTTypeData];
    NSArray<UTType *> *types = pack ? @[pack, UTTypeItem] : @[UTTypeItem];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
                                              initForOpeningContentTypes:types asCopy:NO];
    self.activePicker = picker;
    self.missingWindowTicks = 0;
    picker.allowsMultipleSelection = NO;
    picker.delegate = self;
    picker.modalPresentationStyle = UIModalPresentationFullScreen;
    [root presentViewController:picker animated:YES completion:nil];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    if (controller != self.activePicker) return;
    self.activePicker = nil;
    self.busy = NO;
    PickerState(@"cancel");
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentAtURL:(NSURL *)url {
    [self documentPicker:controller didPickDocumentsAtURLs:@[url]];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (controller != self.activePicker) return;
    self.activePicker = nil;
    NSURL *source = urls.firstObject;
    if (!source) { self.busy = NO; PickerState(@"cancel");return; }
    PickerState(@"opening");
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        @autoreleasepool {
            BOOL scoped = [source startAccessingSecurityScopedResource];
            __block NSString *state = @"read";
            NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 45LL*NSEC_PER_SEC),
                           dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
                @synchronized (coordinator) {
                    NSString *current = [NSString stringWithContentsOfURL:PackDocument(@".pack-import.state")
                                                                encoding:NSUTF8StringEncoding error:NULL];
                    if ([current isEqualToString:@"opening"]) [coordinator cancel];
                }
            });
            NSError *error = nil;
            [coordinator coordinateReadingItemAtURL:source options:NSFileCoordinatorReadingWithoutChanges
                                              error:&error byAccessor:^(NSURL *local) {
                @synchronized (coordinator) { PickerState(@"copy:0"); }
                state = CopySelectedPackage(local);
            }];
            if (scoped) [source stopAccessingSecurityScopedResource];
            dispatch_async(dispatch_get_main_queue(), ^{
                self.busy = NO;
                PickerState(error && ![state isEqualToString:@"ready"] ? @"read" : state);
            });
        }
    });
}
@end
