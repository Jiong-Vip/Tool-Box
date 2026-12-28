#import "NativeBridge.h"
#import <IOKit/IOKitLib.h>
#import <dlfcn.h>
#import <errno.h>
#import <signal.h>
#import <string.h>
#import <sys/sysctl.h>
#import <unistd.h>

// libproc.h / sys/proc_info.h are not in the iOS SDK; declare what we use.
// The symbols exist in libSystem on iOS and work with TrollStore entitlements.
#define PROC_PIDTASKINFO 4
#define PROC_PIDPATHINFO_MAXSIZE 4096

struct proc_taskinfo {
    uint64_t pti_virtual_size;
    uint64_t pti_resident_size;
    uint64_t pti_total_user;
    uint64_t pti_total_system;
    uint64_t pti_threads_user;
    uint64_t pti_threads_system;
    int32_t pti_policy;
    int32_t pti_faults;
    int32_t pti_pageins;
    int32_t pti_cow_faults;
    int32_t pti_messages_sent;
    int32_t pti_messages_received;
    int32_t pti_syscalls_mach;
    int32_t pti_syscalls_unix;
    int32_t pti_csw;
    int32_t pti_threadnum;
    int32_t pti_numrunning;
    int32_t pti_priority;
};

extern int proc_pidinfo(int pid, int flavor, uint64_t arg, void *buffer, int buffersize);
extern int proc_pidpath(int pid, void *buffer, uint32_t buffersize);
extern int proc_name(int pid, void *buffer, uint32_t buffersize);

NSDictionary<NSString *, id> *JTBatteryProperties(void) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault,
                                                       IOServiceMatching("AppleSmartBattery"));
    if (service == IO_OBJECT_NULL) {
        return @{};
    }
    CFMutableDictionaryRef props = NULL;
    kern_return_t kr = IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0);
    IOObjectRelease(service);
    if (kr != KERN_SUCCESS || props == NULL) {
        return @{};
    }
    NSDictionary *result = (__bridge_transfer NSDictionary *)props;
    return result ?: @{};
}

id JTMobileGestaltValue(NSString *key) {
    static void *handle = NULL;
    static CFTypeRef (*MGCopyAnswer)(CFStringRef) = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        handle = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_NOW);
        if (handle != NULL) {
            MGCopyAnswer = (CFTypeRef (*)(CFStringRef))dlsym(handle, "MGCopyAnswer");
        }
    });
    if (MGCopyAnswer == NULL) {
        return nil;
    }
    CFTypeRef value = MGCopyAnswer((__bridge CFStringRef)key);
    if (value == NULL) {
        return nil;
    }
    return (__bridge_transfer id)value;
}

NSArray<NSDictionary<NSString *, id> *> *JTProcessList(void) {
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0};
    size_t size = 0;
    if (sysctl(mib, 4, NULL, &size, NULL, 0) != 0 || size == 0) {
        return @[];
    }
    size += size / 8; // headroom for processes started in the meantime
    struct kinfo_proc *procs = malloc(size);
    if (procs == NULL) {
        return @[];
    }
    if (sysctl(mib, 4, procs, &size, NULL, 0) != 0) {
        free(procs);
        return @[];
    }
    size_t count = size / sizeof(struct kinfo_proc);
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:count];
    char pathBuffer[PROC_PIDPATHINFO_MAXSIZE];
    char nameBuffer[256];

    for (size_t i = 0; i < count; i++) {
        struct kinfo_proc *kp = &procs[i];
        pid_t pid = kp->kp_proc.p_pid;
        if (pid <= 0) {
            continue;
        }
        NSString *name = nil;
        if (proc_name(pid, nameBuffer, sizeof(nameBuffer)) > 0) {
            name = [NSString stringWithUTF8String:nameBuffer];
        }
        if (name.length == 0) {
            name = [NSString stringWithUTF8String:kp->kp_proc.p_comm];
        }
        NSString *path = @"";
        if (proc_pidpath(pid, pathBuffer, sizeof(pathBuffer)) > 0) {
            path = [NSString stringWithUTF8String:pathBuffer] ?: @"";
            if (name.length == 0) {
                name = path.lastPathComponent;
            }
        }
        uint64_t resident = 0;
        uint64_t cpuTime = 0;
        struct proc_taskinfo taskInfo;
        if (proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &taskInfo, sizeof(taskInfo)) == sizeof(taskInfo)) {
            resident = taskInfo.pti_resident_size;
            cpuTime = taskInfo.pti_total_user + taskInfo.pti_total_system;
        }
        double start = (double)kp->kp_proc.p_starttime.tv_sec
                     + (double)kp->kp_proc.p_starttime.tv_usec / 1000000.0;
        [result addObject:@{
            @"pid": @(pid),
            @"ppid": @(kp->kp_eproc.e_ppid),
            @"uid": @(kp->kp_eproc.e_ucred.cr_uid),
            @"status": @(kp->kp_proc.p_stat),
            @"name": name ?: @"",
            @"path": path,
            @"residentSize": @(resident),
            @"cpuTime": @(cpuTime),
            @"startTime": @(start),
        }];
    }
    free(procs);
    return result;
}

BOOL JTKillProcess(int pid, int signal, NSString **errorMessage) {
    if (kill(pid, signal) == 0) {
        return YES;
    }
    if (errorMessage != NULL) {
        *errorMessage = [NSString stringWithFormat:@"%s (errno %d)", strerror(errno), errno];
    }
    return NO;
}

NSString *JTSysctlString(NSString *name) {
    size_t size = 0;
    if (sysctlbyname(name.UTF8String, NULL, &size, NULL, 0) != 0 || size == 0) {
        return nil;
    }
    char *buffer = malloc(size);
    if (buffer == NULL) {
        return nil;
    }
    NSString *result = nil;
    if (sysctlbyname(name.UTF8String, buffer, &size, NULL, 0) == 0) {
        result = [NSString stringWithUTF8String:buffer];
    }
    free(buffer);
    return result;
}

long long JTSysctlInt64(NSString *name) {
    long long value = 0;
    size_t size = sizeof(value);
    if (sysctlbyname(name.UTF8String, &value, &size, NULL, 0) != 0) {
        int32_t value32 = 0;
        size = sizeof(value32);
        if (sysctlbyname(name.UTF8String, &value32, &size, NULL, 0) == 0) {
            return value32;
        }
        return 0;
    }
    return value;
}


#import <mach/mach.h>
#import <spawn.h>
#import <sys/wait.h>

extern char **environ;

int JTSpawnAndWait(NSString *path, NSArray<NSString *> *arguments) {
    NSMutableArray<NSString *> *all = [NSMutableArray arrayWithObject:path];
    [all addObjectsFromArray:arguments];
    char **argv = calloc(all.count + 1, sizeof(char *));
    for (NSUInteger i = 0; i < all.count; i++) {
        argv[i] = (char *)all[i].UTF8String;
    }
    pid_t pid = 0;
    int rc = posix_spawn(&pid, path.UTF8String, NULL, NULL, argv, environ);
    free(argv);
    if (rc != 0) {
        return -1;
    }
    int status = 0;
    while (waitpid(pid, &status, 0) < 0) {
        if (errno != EINTR) return -1;
    }
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    return -1;
}


NSDictionary<NSString *, NSNumber *> *JTSystemStats(void) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    host_cpu_load_info_data_t cpuInfo;
    mach_msg_type_number_t count = HOST_CPU_LOAD_INFO_COUNT;
    if (host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO,
                        (host_info_t)&cpuInfo, &count) == KERN_SUCCESS) {
        result[@"cpuUser"] = @(cpuInfo.cpu_ticks[CPU_STATE_USER]);
        result[@"cpuSystem"] = @(cpuInfo.cpu_ticks[CPU_STATE_SYSTEM]);
        result[@"cpuIdle"] = @(cpuInfo.cpu_ticks[CPU_STATE_IDLE]);
        result[@"cpuNice"] = @(cpuInfo.cpu_ticks[CPU_STATE_NICE]);
    }
    vm_statistics64_data_t vmStats;
    count = HOST_VM_INFO64_COUNT;
    vm_size_t pageSize = 0;
    host_page_size(mach_host_self(), &pageSize);
    if (host_statistics64(mach_host_self(), HOST_VM_INFO64,
                          (host_info64_t)&vmStats, &count) == KERN_SUCCESS && pageSize > 0) {
        uint64_t usedPages = (uint64_t)vmStats.active_count + vmStats.wire_count
            + vmStats.compressor_page_count + vmStats.speculative_count;
        result[@"memUsed"] = @(usedPages * pageSize);
    }
    result[@"memTotal"] = @([NSProcessInfo processInfo].physicalMemory);
    return result;
}


#define POSIX_SPAWN_PERSONA_FLAGS_OVERRIDE 1
extern int posix_spawnattr_set_persona_np(const posix_spawnattr_t *attr, uid_t personaId, uint32_t flags);
extern int posix_spawnattr_set_persona_uid_np(const posix_spawnattr_t *attr, uid_t uid);
extern int posix_spawnattr_set_persona_gid_np(const posix_spawnattr_t *attr, uid_t gid);

int JTSpawnRootHelper(NSArray<NSString *> *arguments) {
    NSString *helperPath = [[NSBundle mainBundle].bundlePath
        stringByAppendingPathComponent:@"toolboxhelper"];
    NSMutableArray<NSString *> *args = [NSMutableArray arrayWithObject:@"toolboxhelper"];
    [args addObjectsFromArray:arguments];
    char **argv = calloc(args.count + 1, sizeof(char *));
    for (NSUInteger i = 0; i < args.count; i++) {
        argv[i] = strdup(args[i].UTF8String);
    }
    posix_spawnattr_t attr;
    posix_spawnattr_init(&attr);
    posix_spawnattr_set_persona_np(&attr, 99, POSIX_SPAWN_PERSONA_FLAGS_OVERRIDE);
    posix_spawnattr_set_persona_uid_np(&attr, 0);
    posix_spawnattr_set_persona_gid_np(&attr, 0);
    pid_t pid = 0;
    int spawnError = posix_spawn(&pid, helperPath.UTF8String, NULL, &attr, argv, NULL);
    posix_spawnattr_destroy(&attr);
    for (NSUInteger i = 0; i < args.count; i++) free(argv[i]);
    free(argv);
    if (spawnError != 0 || pid <= 0) return -1;
    int status = 0;
    while (waitpid(pid, &status, 0) == -1 && errno == EINTR) {}
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    return -1;
}
