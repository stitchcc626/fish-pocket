#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Thin C surface over the iSH-ARM64 in-process Linux kernel.
int FPLinuxISHIsAvailable(void);
int FPLinuxISHBoot(const char *rootPath, NSError * _Nullable * _Nullable error);
void FPLinuxISHShutdown(void);
NSDictionary<NSString *, id> *FPLinuxISHExec(NSString *command,
                                            NSString *cwd,
                                            NSDictionary<NSString *, NSString *> *env,
                                            NSTimeInterval timeout);

NS_ASSUME_NONNULL_END
