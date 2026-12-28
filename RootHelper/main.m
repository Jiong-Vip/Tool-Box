// toolboxhelper: freeze/unfreeze one app by chmod-ing its executable.
// Usage: toolboxhelper chmod <0=freeze|1=unfreeze> <executablePath>
#import <Foundation/Foundation.h>
#import <sys/stat.h>
int main(int argc, char *argv[]) {
    @autoreleasepool {
        if (argc != 4 || strcmp(argv[1], "chmod") != 0) return 2;
        BOOL unfreeze = strcmp(argv[2], "1") == 0;
        NSString *path = [NSString stringWithUTF8String:argv[3]];
        if (!([path hasPrefix:@"/var/containers/Bundle/Application/"] ||
              [path hasPrefix:@"/private/var/containers/Bundle/Application/"]) ||
            [path containsString:@".."] ||
            ![path containsString:@".app/"]) {
            return 3;
        }
        return chmod(path.UTF8String, unfreeze ? 0755 : 0000) == 0 ? 0 : 4;
    }
}
