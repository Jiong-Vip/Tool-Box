#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// All properties of the AppleSmartBattery IOKit service (empty dict on failure).
NSDictionary<NSString *, id> *JTBatteryProperties(void);

/// MGCopyAnswer via libMobileGestalt, nil when the key is unavailable.
id _Nullable JTMobileGestaltValue(NSString *key);

/// Snapshot of all processes: pid, ppid, uid, status, name, path,
/// residentSize (bytes), cpuTime (nanoseconds, user+system), startTime (epoch).
NSArray<NSDictionary<NSString *, id> *> *JTProcessList(void);

/// Send a signal to a process. Returns YES on success.
BOOL JTKillProcess(int pid, int signal, NSString *_Nullable *_Nullable errorMessage);

NSString *_Nullable JTSysctlString(NSString *name);
long long JTSysctlInt64(NSString *name);

/// Whole-device stats: cpu ticks (user/system/idle/nice), memory used/total bytes.
NSDictionary<NSString *, NSNumber *> *JTSystemStats(void);

/// Spawn the bundled root helper as root (persona override) and wait.
/// Returns exit status, or -1 if spawn failed.
int JTSpawnRootHelper(NSArray<NSString *> *arguments);

/// Run a command and wait; returns exit status, or -1 if spawn failed.
int JTSpawnAndWait(NSString *path, NSArray<NSString *> *arguments);

NS_ASSUME_NONNULL_END
