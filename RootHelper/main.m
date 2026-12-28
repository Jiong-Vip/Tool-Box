// ToolBox root helper: only uninstalls one app, with strict path validation.
// Usage: toolboxhelper uninstall <bundleID> <bundlePath> <dataPath|-> [groupPath...]
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

// LSApplicationWorkspace is in a private framework; resolve dynamically.
static id defaultWorkspace(void) {
    Class cls = NSClassFromString(@"LSApplicationWorkspace");
    return [cls performSelector:@selector(defaultWorkspace)];
}

static BOOL hasPrefix(NSString *path, NSString *prefix) {
    return [path hasPrefix:prefix] && ![path containsString:@".."];
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        if (argc < 5 || strcmp(argv[1], "uninstall") != 0) return 2;
        NSString *bundleID = [NSString stringWithUTF8String:argv[2]];
        NSString *bundlePath = [NSString stringWithUTF8String:argv[3]];
        NSString *dataPath = [NSString stringWithUTF8String:argv[4]];

        // Never touch Apple system apps, TrollStore itself, or ToolBox.
        if ([bundleID hasPrefix:@"com.apple."] ||
            [bundleID hasPrefix:@"com.opa334."] ||
            [bundleID isEqualToString:@"com.jiong.toolbox"]) {
            return 3;
        }
        if (!hasPrefix(bundlePath, @"/var/containers/Bundle/Application/")) return 4;

        NSFileManager *fm = [NSFileManager defaultManager];
        if (![dataPath isEqualToString:@"-"] &&
            hasPrefix(dataPath, @"/var/mobile/Containers/Data/Application/")) {
            [fm removeItemAtPath:dataPath error:nil];
        }
        for (int i = 5; i < argc; i++) {
            NSString *group = [NSString stringWithUTF8String:argv[i]];
            if (hasPrefix(group, @"/var/mobile/Containers/Shared/AppGroup/")) {
                [fm removeItemAtPath:group error:nil];
            }
        }

        id ws = defaultWorkspace();
        BOOL (*uninstallFn)(id, SEL, NSString *, id) =
            (BOOL (*)(id, SEL, NSString *, id))[ws methodForSelector:@selector(uninstallApplication:withOptions:)];
        if (uninstallFn && uninstallFn(ws, @selector(uninstallApplication:withOptions:), bundleID, nil)) return 0;

        NSString *container = [bundlePath stringByDeletingLastPathComponent];
        if (![fm removeItemAtPath:container error:nil]) return 5;
        BOOL (*unregisterFn)(id, SEL, NSURL *) =
            (BOOL (*)(id, SEL, NSURL *))[ws methodForSelector:@selector(unregisterApplication:)];
        if (unregisterFn) unregisterFn(ws, @selector(unregisterApplication:), [NSURL fileURLWithPath:bundlePath]);
        return 0;
    }
}
