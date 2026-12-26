#import <Foundation/Foundation.h>
#import <pthread.h>
#import "LinuxISHRuntime.h"
#import "Vendor/ISHShellExecutor.h"

#include "kernel/init.h"
#include "kernel/calls.h"
#include "kernel/task.h"
#include "kernel/fs.h"
#include "fs/fake.h"
#include "fs/dev.h"
#include "fs/devices.h"
#include "fs/real.h"
#include "fs/tty.h"
#include "fs/proc.h"

NSString *const ProcessExitedNotification = @"ProcessExitedNotification";

static void fp_ish_exit_hook(struct task *task, int code) {
    int pid = task->pid;
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:ProcessExitedNotification
                                                            object:@(pid)
                                                          userInfo:@{@"pid": @(pid), @"code": @(code)}];
    });
}

static void fp_ish_die(const char *msg) {
    NSLog(@"iSH kernel error: %s", msg ?: "(null)");
    pthread_exit(NULL);
}

static int fp_ish_booted = 0;

bool FPLinuxISHIsAvailable(void) { return true; }

int FPLinuxISHBoot(const char *rootPath, NSError **error) {
    if (fp_ish_booted) return 0;
    int err;
    err = mount_root(&fakefs, rootPath);
    if (err < 0) {
        if (error) *error = [NSError errorWithDomain:@"FPIsh" code:err userInfo:@{NSLocalizedDescriptionKey: @"mount_root 失败"}];
        return err;
    }
    fakefs_set_rootfs_data_path(rootPath);
    err = become_first_process();
    if (err < 0) {
        if (error) *error = [NSError errorWithDomain:@"FPIsh" code:err userInfo:@{NSLocalizedDescriptionKey: @"become_first_process 失败"}];
        return err;
    }
    current->thread = pthread_self();
    fs_register(&procfs);
    fs_register(&devptsfs);
    die_handler = fp_ish_die;
    exit_hook = fp_ish_exit_hook;
    generic_mknodat(AT_PWD, "/dev/null", S_IFCHR|0666, dev_make(MEM_MAJOR, DEV_NULL_MINOR));
    generic_mknodat(AT_PWD, "/dev/zero", S_IFCHR|0666, dev_make(MEM_MAJOR, DEV_ZERO_MINOR));
    generic_mknodat(AT_PWD, "/dev/random", S_IFCHR|0666, dev_make(MEM_MAJOR, DEV_RANDOM_MINOR));
    generic_mknodat(AT_PWD, "/dev/urandom", S_IFCHR|0666, dev_make(MEM_MAJOR, DEV_URANDOM_MINOR));
    generic_mknodat(AT_PWD, "/dev/tty", S_IFCHR|0666, dev_make(TTY_CONSOLE_MAJOR, 1));
    do_mount(&procfs, "proc", "/proc", "proc", 0);
    do_mount(&devptsfs, "devpts", "/dev/pts", "devpts", 0);
    fp_ish_booted = 1;
    return 0;
}

NSDictionary *FPLinuxISHExec(NSString *command, NSString *cwd, NSDictionary<NSString *, NSString *> *env, NSTimeInterval timeout) {
    NSMutableString *script = [NSMutableString string];
    if (cwd.length) {
        [script appendFormat:@"cd '%@' 2>/dev/null || cd /; ", [cwd stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"]];
    }
    for (NSString *key in env) {
        NSString *value = env[key];
        [script appendFormat:@"export %@='%@'; ", key, [value stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"]];
    }
    [script appendString:command];
    __block ISHShellExecutionResult *result = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [ISHShellExecutor executeCommand:script lineCallback:nil completion:^(ISHShellExecutionResult *r) {
        result = r;
        dispatch_semaphore_signal(sem);
    }];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MAX(timeout, 1) * NSEC_PER_SEC)));
    if (result == nil) {
        return @{@"stdout": @"", @"stderr": @"Command timed out", @"exitCode": @-1};
    }
    return @{@"stdout": result.output ?: @"", @"stderr": result.errorOutput ?: @"", @"exitCode": @(result.exitCode)};
}

void FPLinuxISHShutdown(void) {
    fp_ish_booted = 0;
}
