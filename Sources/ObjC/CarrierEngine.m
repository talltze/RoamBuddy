#import "CarrierEngine.h"
#import "WQAccess.h"
#import "WQAccessSafety.h"
#import "WQHotdog.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <unistd.h>

NSString * const CSCarrierBundleLinksPath = @"/private/var/mobile/Library/Carrier Bundles/BundleLinks";
NSString * const CSCarrierPreferencesPath = @"/private/var/mobile/Library/Carrier Bundles/Library/Preferences";
NSString * const CSCarrierOverlayPath = @"/private/var/mobile/Library/Carrier Bundles/Overlay";
NSString * const CSSystemCarrierBundlesPath = @"/System/Library/Carrier Bundles/iPhone";
NSString * const CSCarrier1LinkName = @"Carrier1Bundle.bundle";
NSString * const CSCarrier2LinkName = @"Carrier2Bundle.bundle";

NSString * const CSCMCCBundlePath = @"/System/Library/Carrier Bundles/iPhone/46000";
NSString * const CSCMCCNamedBundlePath = @"/System/Library/Carrier Bundles/iPhone/CMCC_cn.bundle";
NSString * const CSCMHKBundlePath = @"/System/Library/Carrier Bundles/iPhone/45412";
NSString * const CSCMHKNamedBundlePath = @"/System/Library/Carrier Bundles/iPhone/CMCC_hk.bundle";
NSString * const CSCTMBundlePath = @"/System/Library/Carrier Bundles/iPhone/45501";
NSString * const CSCTMNamedBundlePath = @"/System/Library/Carrier Bundles/iPhone/CTM_mo.bundle";
NSString * const CSUnicomBundlePath = @"/System/Library/Carrier Bundles/iPhone/46001";
NSString * const CSUnicomNamedBundlePath = @"/System/Library/Carrier Bundles/iPhone/Unicom_cn.bundle";
NSString * const CSCTCNBundlePath = @"/System/Library/Carrier Bundles/iPhone/46003";
NSString * const CSCTCNNamedBundlePath = @"/System/Library/Carrier Bundles/iPhone/ChinaTelecom_cn.bundle";
NSString * const CSCBNBundlePath = @"/System/Library/Carrier Bundles/iPhone/46015";
NSString * const CSCBNNamedBundlePath = @"/System/Library/Carrier Bundles/iPhone/CBN_cn.bundle";
NSString * const CSNonPublicBundlePath = @"/System/Library/Carrier Bundles/iPhone/315010";
NSString * const CSNonPublicNamedBundlePath = @"/System/Library/Carrier Bundles/iPhone/NonPublicNetwork.bundle";

@implementation CSBackupItem
@end

@implementation CSWorkspaceStatus
@end

@implementation CSOperationResult
@end

@implementation CSResetResult
@end

@implementation CSCarrierBundleEntry
@end

#pragma mark - Common Helpers

static BOOL CSValidLinkName(NSString *linkName)
{
    return [linkName isEqualToString:CSCarrier1LinkName] || [linkName isEqualToString:CSCarrier2LinkName];
}

static NSString *CSBackupPrefix(NSString *linkName)
{
    return [linkName stringByAppendingString:@"."];
}

static NSString *CSErrorText(int error)
{
    const char *text = strerror(error);
    return text ? [NSString stringWithUTF8String:text] : @"Unknown error";
}

static BOOL CSIsDenied(int error)
{
    return error == EACCES || error == EPERM;
}

static BOOL CSLstat(NSString *path, struct stat *st)
{
    int saved = errno;
    if (lstat(path.fileSystemRepresentation, st) == 0) return YES;
    int error = errno;
    if (!CSIsDenied(error)) { errno = error; return NO; }
    BOOL ok = wq_stat(path, st);
    if (!ok && errno == 0) errno = saved;
    return ok;
}

static NSString *_Nullable CSReadLink(NSString *path)
{
    char buffer[PATH_MAX] = {0};
    ssize_t length = readlink(path.fileSystemRepresentation, buffer, sizeof(buffer) - 1);
    if (length < 0 && CSIsDenied(errno)) {
        NSString *parent = path.stringByDeletingLastPathComponent;
        if (parent.length) wq_grant(parent);
        length = readlink(path.fileSystemRepresentation, buffer, sizeof(buffer) - 1);
        if (length < 0 && CSIsDenied(errno)) {
            wq_grant(path);
            length = readlink(path.fileSystemRepresentation, buffer, sizeof(buffer) - 1);
        }
    }
    if (length <= 0 || (NSUInteger)length >= sizeof(buffer)) return nil;
    return [[NSString alloc] initWithBytes:buffer length:(NSUInteger)length encoding:NSUTF8StringEncoding];
}

static CSLinkKind CSLinkKindFromMode(mode_t mode)
{
    if (S_ISLNK(mode)) return CSLinkKindSymbolicLink;
    if (S_ISDIR(mode)) return CSLinkKindDirectory;
    if (S_ISREG(mode)) return CSLinkKindRegularFile;
    return CSLinkKindOther;
}

static BOOL CSValidPath(NSString *path)
{
    if (![path isKindOfClass:NSString.class] || !path.length || ![path isAbsolutePath]) return NO;
    if ([path rangeOfString:@"\0"].location != NSNotFound) return NO;
    for (NSString *part in path.pathComponents) {
        if ([part isEqualToString:@".."] || [part isEqualToString:@"."]) return NO;
    }
    return YES;
}

static BOOL CSValidBackupName(NSString *name)
{
    if (![name isKindOfClass:NSString.class] || !name.length) return NO;
    if ([name containsString:@"/"] || [name rangeOfString:@"\0"].location != NSNotFound) return NO;
    if ([name isEqualToString:@"."] || [name isEqualToString:@".."]) return NO;
    return YES;
}

static BOOL CSIsAutomaticBackupName(NSString *name, NSString *linkName)
{
    NSString *switchPrefix = [linkName stringByAppendingString:@".carrierswitch-"];
    NSString *restorePrefix = [linkName stringByAppendingString:@".carrierswitch.replaced-"];
    return ([name hasPrefix:switchPrefix] && [name hasSuffix:@".bak"]) || [name hasPrefix:restorePrefix];
}

static NSDictionary<NSString *, NSNumber *> *_Nullable CSIdentity(NSString *path)
{
    return wq_item_identity(path);
}

static CSWorkspaceStatus *CSBaseStatus(NSString *directoryPath, NSString *linkName)
{
    CSWorkspaceStatus *status = [CSWorkspaceStatus new];
    status.directoryPath = WQCanonicalVarPath(directoryPath);
    status.directoryModeString = @"";
    status.linkName = linkName ?: @"";
    status.backups = @[];
    status.hotdogStatus = wq_hotdog_status() ?: @"unknown";
    status.hotdogCarrierState = (NSInteger)wq_hotdog_carrier_state();
    status.worseQueryAvailable = wq_worse_query_available();
    status.appGroupIdentifier = wq_app_group();
    return status;
}

#pragma mark - Workspace Inspection & Symlink Engine

CSWorkspaceStatus *CSInspectWorkspace(NSString *directoryPath, NSString *linkName)
{
    NSString *directory = WQCanonicalVarPath(directoryPath ?: @"");
    CSWorkspaceStatus *status = CSBaseStatus(directory, linkName);
    if (!CSValidPath(directory)) {
        status.accessError = @"无效的 BundleLinks 路径";
        return status;
    }
    if (!CSValidLinkName(linkName)) {
        status.accessError = @"不支持的卡槽链接名";
        return status;
    }

    struct stat directoryStat;
    if (!CSLstat(directory, &directoryStat)) {
        int error = errno;
        if (error == ENOENT) {
            status.accessError = @"找不到 BundleLinks 目录";
        } else if (CSIsDenied(error)) {
            status.accessError = [NSString stringWithFormat:@"没有读取 BundleLinks 的权限（%@）", CSErrorText(error)];
        } else {
            status.accessError = [NSString stringWithFormat:@"无法读取 BundleLinks：%@", CSErrorText(error)];
        }
        status.hotdogStatus = wq_hotdog_status() ?: @"unknown";
        status.hotdogCarrierState = (NSInteger)wq_hotdog_carrier_state();
        return status;
    }

    if (!S_ISDIR(directoryStat.st_mode)) {
        status.accessError = @"BundleLinks 路径不是一个文件夹";
        return status;
    }

    status.directoryExists = YES;
    status.directoryMode = (unsigned int)(directoryStat.st_mode & 07777);
    status.directoryModeString = [NSString stringWithFormat:@"%04o", status.directoryMode];

    NSString *listError = nil;
    NSArray<NSString *> *names = wq_list(directory, &listError);
    if (!names) {
        status.accessError = [NSString stringWithFormat:@"没有列出 BundleLinks 的权限%@",
                              listError.length ? [NSString stringWithFormat:@"（%@）", listError] : @""];
        status.hotdogStatus = wq_hotdog_status() ?: @"unknown";
        status.hotdogCarrierState = (NSInteger)wq_hotdog_carrier_state();
        return status;
    }

    status.accessReady = YES;
    status.directoryReadable = YES;

    NSString *linkPath = [directory stringByAppendingPathComponent:linkName];
    struct stat linkStat;
    if (CSLstat(linkPath, &linkStat)) {
        status.linkKind = CSLinkKindFromMode(linkStat.st_mode);
        if (status.linkKind == CSLinkKindSymbolicLink) {
            status.linkTarget = CSReadLink(linkPath);
            if (!status.linkTarget.length) {
                status.linkKind = CSLinkKindOther;
            } else {
                struct stat targetStat;
                if (CSLstat(status.linkTarget, &targetStat)) {
                    status.linkTargetExists = YES;
                    status.linkTargetIsDirectory = S_ISDIR(targetStat.st_mode);
                }
            }
        }
    } else if (errno != ENOENT) {
        status.linkKind = CSLinkKindOther;
    }

    NSMutableArray<CSBackupItem *> *backups = [NSMutableArray array];
    for (NSString *name in names) {
        if (![name hasPrefix:CSBackupPrefix(linkName)] || [name isEqualToString:linkName]) continue;
        NSString *candidate = [directory stringByAppendingPathComponent:name];
        struct stat candidateStat;
        if (!CSLstat(candidate, &candidateStat) || !S_ISLNK(candidateStat.st_mode)) continue;
        NSString *target = CSReadLink(candidate);
        if (!target.length) continue;
        CSBackupItem *item = [CSBackupItem new];
        item.name = name;
        item.target = target;
        item.automatic = CSIsAutomaticBackupName(name, linkName);
        item.savedAt = candidateStat.st_ctime;
        [backups addObject:item];
    }
    [backups sortUsingComparator:^NSComparisonResult(CSBackupItem *a, CSBackupItem *b) {
        if (a.savedAt != b.savedAt) return a.savedAt > b.savedAt ? NSOrderedAscending : NSOrderedDescending;
        return [b.name compare:a.name options:NSNumericSearch];
    }];
    status.backups = backups;
    status.hotdogStatus = wq_hotdog_status() ?: @"unknown";
    status.hotdogCarrierState = (NSInteger)wq_hotdog_carrier_state();
    return status;
}

static CSOperationResult *CSMakeResult(BOOL ok, NSString *message, CSWorkspaceStatus *status)
{
    CSOperationResult *result = [CSOperationResult new];
    result.ok = ok;
    result.message = message;
    result.status = status;
    result.warnings = @[];
    return result;
}

static BOOL CSSetDirectoryMode(NSString *directory, unsigned int mode, NSString **errorText)
{
    NSDictionary<NSString *, NSNumber *> *identity = CSIdentity(directory);
    if (!identity) {
        if (errorText) *errorText = [NSString stringWithFormat:@"无法读取目录信息：%@", CSErrorText(errno)];
        return NO;
    }
    NSString *error = nil;
    BOOL ok = wq_chmod_expecting(directory, (mode_t)(mode & 0777), identity, &error);
    if (!ok && errorText) *errorText = error.length ? error : @"修改目录权限失败";
    return ok;
}

static void CSPruneAutomaticBackups(NSString *directory,
                                    NSString *linkName,
                                    NSString *keepName,
                                    NSMutableArray<NSString *> *warnings)
{
    struct stat keepStat;
    NSString *keepPath = [directory stringByAppendingPathComponent:keepName];
    NSArray<NSString *> *names = wq_list(directory, NULL);
    if (!names || !CSLstat(keepPath, &keepStat) || !S_ISLNK(keepStat.st_mode)) {
        [warnings addObject:@"无法确认最新备份，旧的自动备份未清理"];
        return;
    }
    for (NSString *name in names) {
        if ([name isEqualToString:keepName] || !CSIsAutomaticBackupName(name, linkName)) continue;
        NSString *path = [directory stringByAppendingPathComponent:name];
        struct stat st;
        if (!CSLstat(path, &st) || !S_ISLNK(st.st_mode)) continue;
        NSString *error = nil;
        if (!wq_delete_expecting(path, wq_identity_for_stat(&st), &error)) {
            [warnings addObject:[NSString stringWithFormat:@"旧的自动备份 %@ 未能清理：%@", name, error ?: @"unknown"]];
        }
    }
}

static NSString *CSUniqueReplacementName(NSString *directory, NSString *linkName)
{
    NSString *base = [NSString stringWithFormat:@"%@.carrierswitch.replaced-%lld",
                      linkName, (long long)time(NULL)];
    for (NSUInteger i = 1; i < 1000; i++) {
        NSString *name = i == 1 ? base : [base stringByAppendingFormat:@"-%lu", (unsigned long)i];
        struct stat st;
        if (!CSLstat([directory stringByAppendingPathComponent:name], &st)) {
            if (errno == ENOENT) return name;
        }
    }
    return [NSString stringWithFormat:@"%@.carrierswitch.replaced-%@", linkName, NSUUID.UUID.UUIDString];
}

static BOOL CSCreateSymlink(NSString *target, NSString *path)
{
    if (symlink(target.fileSystemRepresentation, path.fileSystemRepresentation) == 0) return YES;
    if (!CSIsDenied(errno)) return NO;
    wq_grant(path.stringByDeletingLastPathComponent);
    int saved = errno;
    if (symlink(target.fileSystemRepresentation, path.fileSystemRepresentation) == 0) return YES;
    errno = saved;
    if (!CSIsDenied(errno)) return NO;
    wq_grant(path);
    return symlink(target.fileSystemRepresentation, path.fileSystemRepresentation) == 0;
}

static BOOL CSUnlinkIfPresent(NSString *path)
{
    if (unlink(path.fileSystemRepresentation) == 0) return YES;
    if (errno == ENOENT) return YES;
    if (CSIsDenied(errno)) {
        wq_grant(path.stringByDeletingLastPathComponent);
        if (unlink(path.fileSystemRepresentation) == 0) return YES;
        if (errno == ENOENT) return YES;
    }
    return NO;
}

static BOOL CSRollbackSwitch(NSString *directory,
                             NSString *linkName,
                             NSString *backupName,
                             NSDictionary<NSString *, NSNumber *> *_Nullable madeIdentity,
                             BOOL directoryWasUnlocked,
                             unsigned int originalDirectoryMode,
                             NSMutableArray<NSString *> *warnings)
{
    NSString *linkPath = [directory stringByAppendingPathComponent:linkName];
    NSString *backupPath = [directory stringByAppendingPathComponent:backupName];
    NSString *error = nil;
    BOOL linkHandled = YES;

    struct stat linkStat;
    if (CSLstat(linkPath, &linkStat)) {
        NSDictionary<NSString *, NSNumber *> *currentIdentity = wq_identity_for_stat(&linkStat);
        BOOL isOurs = S_ISLNK(linkStat.st_mode) && madeIdentity &&
                      [currentIdentity isEqualToDictionary:madeIdentity];
        if (!isOurs) {
            linkHandled = NO;
            [warnings addObject:@"回滚时发现链接被其他操作改动，未覆盖它；请检查备份"];
        } else {
            NSString *tempName = [NSString stringWithFormat:@".%@.carrierswitch-rollback-%@", linkName,
                                  NSUUID.UUID.UUIDString];
            NSString *tempPath = [directory stringByAppendingPathComponent:tempName];
            if (wq_rename_expecting(linkPath, tempName, currentIdentity, &error)) {
                if (!CSUnlinkIfPresent(tempPath)) {
                    [warnings addObject:[NSString stringWithFormat:@"回滚时无法清理临时链接：%@", CSErrorText(errno)]];
                }
            } else {
                linkHandled = NO;
                [warnings addObject:[NSString stringWithFormat:@"回滚时撤销新链接失败：%@", error ?: @"unknown"]];
            }
        }
    } else if (errno != ENOENT) {
        linkHandled = NO;
        [warnings addObject:[NSString stringWithFormat:@"回滚时无法检查新链接：%@", CSErrorText(errno)]];
    }

    BOOL restored = NO;
    struct stat backupStat;
    if (linkHandled && CSLstat(backupPath, &backupStat)) {
        NSDictionary<NSString *, NSNumber *> *identity = wq_identity_for_stat(&backupStat);
        restored = wq_rename_expecting(backupPath, linkName, identity, &error);
        if (!restored) {
            [warnings addObject:[NSString stringWithFormat:@"原备份回滚失败：%@", error ?: @"unknown"]];
        }
    } else if (linkHandled) {
        [warnings addObject:@"回滚时找不到原来的备份符号链接"];
    }

    if (directoryWasUnlocked) {
        NSString *permissionError = nil;
        if (!CSSetDirectoryMode(directory, originalDirectoryMode & 0777, &permissionError)) {
            [warnings addObject:[NSString stringWithFormat:@"回滚时恢复目录权限失败：%@", permissionError ?: @"unknown"]];
        }
    }
    return restored;
}

static CSOperationResult *CSSwitchLinkInternal(NSString *directoryPath,
                                               NSString *linkName,
                                               NSString *target,
                                               NSString *backupName,
                                               BOOL lockDirectory,
                                               BOOL allowUnverifiedTarget)
{
    NSString *directory = WQCanonicalVarPath(directoryPath ?: @"");
    NSMutableArray<NSString *> *warnings = [NSMutableArray array];
    if (!CSValidLinkName(linkName)) {
        return CSMakeResult(NO, @"不支持的卡槽链接名", CSInspectWorkspace(directory, CSCarrier1LinkName));
    }
    CSWorkspaceStatus *before = CSInspectWorkspace(directory, linkName);
    if (!before.accessReady) {
        return CSMakeResult(NO, before.accessError ?: @"没有 BundleLinks 的访问权限", before);
    }
    if (!CSValidPath(target)) {
        return CSMakeResult(NO, @"目标路径无效", before);
    }
    if (!CSValidBackupName(backupName)) {
        return CSMakeResult(NO, @"备份文件名无效", before);
    }
    if (![backupName hasPrefix:CSBackupPrefix(linkName)]) {
        return CSMakeResult(NO, [NSString stringWithFormat:@"备份文件名必须以 %@. 开头", linkName], before);
    }

    if (before.linkKind == CSLinkKindMissing) {
        return CSMakeResult(NO, [NSString stringWithFormat:@"找不到 %@，未做任何修改", linkName], before);
    }
    if (before.linkKind != CSLinkKindSymbolicLink || !before.linkTarget.length) {
        return CSMakeResult(NO, [NSString stringWithFormat:@"当前 %@ 不是符号链接；为保护现有数据，未做修改", linkName], before);
    }

    NSString *linkPath = [directory stringByAppendingPathComponent:linkName];
    NSString *backupPath = [directory stringByAppendingPathComponent:backupName];
    struct stat backupStat;
    if (CSLstat(backupPath, &backupStat)) {
        return CSMakeResult(NO, [NSString stringWithFormat:@"备份文件名已存在：%@", backupName], before);
    }

    struct stat targetStat;
    BOOL targetKnown = CSLstat(target, &targetStat);
    if (!targetKnown && errno == ENOENT && !allowUnverifiedTarget) {
        return CSMakeResult(NO, [NSString stringWithFormat:@"目标不存在：%@", target], before);
    } else if (!targetKnown) {
        [warnings addObject:[NSString stringWithFormat:@"无法预先确认目标是否存在（%@），将通过符号链接指向它",
                             CSErrorText(errno)]];
    }

    unsigned int originalMode = before.directoryMode;
    BOOL wasUnlocked = (originalMode & S_IWUSR) == 0;
    if (wasUnlocked) {
        NSString *permissionError = nil;
        if (!CSSetDirectoryMode(directory, (originalMode & 0777) | S_IWUSR, &permissionError)) {
            return CSMakeResult(NO, [NSString stringWithFormat:@"无法临时解锁目录：%@", permissionError ?: @"unknown"], before);
        }
    }

    NSString *oldTarget = before.linkTarget;
    NSDictionary<NSString *, NSNumber *> *oldIdentity = CSIdentity(linkPath);
    NSString *error = nil;
    if (!oldIdentity || !wq_rename_expecting(linkPath, backupName, oldIdentity, &error)) {
        if (wasUnlocked) CSSetDirectoryMode(directory, originalMode, NULL);
        return CSMakeResult(NO, [NSString stringWithFormat:@"无法备份原链接：%@", error ?: @"文件已变化"], CSInspectWorkspace(directory, linkName));
    }

    NSString *tempName = [NSString stringWithFormat:@".%@.carrierswitch-%@", linkName, NSUUID.UUID.UUIDString];
    NSString *tempPath = [directory stringByAppendingPathComponent:tempName];
    NSDictionary<NSString *, NSNumber *> *madeIdentity = nil;
    BOOL made = CSCreateSymlink(target, tempPath);
    if (made) {
        struct stat tempStat;
        if (CSLstat(tempPath, &tempStat)) madeIdentity = wq_identity_for_stat(&tempStat);
    }
    if (!made || !madeIdentity) {
        int createErr = errno;
        CSRollbackSwitch(directory, linkName, backupName, nil, wasUnlocked, originalMode, warnings);
        CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
        CSOperationResult *result = CSMakeResult(NO, [NSString stringWithFormat:@"无法创建新的符号链接：%@", CSErrorText(createErr)], after);
        result.backupName = backupName;
        result.previousTarget = oldTarget;
        result.rollbackAttempted = YES;
        result.rollbackSucceeded = (after.linkKind == CSLinkKindSymbolicLink && [after.linkTarget isEqualToString:oldTarget]);
        result.warnings = warnings.copy;
        result.directoryModeBefore = originalMode;
        result.directoryModeAfter = after.directoryMode;
        return result;
    }

    if (!wq_rename_expecting(tempPath, linkName, madeIdentity, &error)) {
        CSUnlinkIfPresent(tempPath);
        CSRollbackSwitch(directory, linkName, backupName, nil, wasUnlocked, originalMode, warnings);
        CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
        CSOperationResult *result = CSMakeResult(NO, [NSString stringWithFormat:@"无法启用新链接：%@", error ?: @"未知错误"], after);
        result.backupName = backupName;
        result.previousTarget = oldTarget;
        result.rollbackAttempted = YES;
        result.rollbackSucceeded = (after.linkKind == CSLinkKindSymbolicLink && [after.linkTarget isEqualToString:oldTarget]);
        result.warnings = warnings.copy;
        result.directoryModeBefore = originalMode;
        result.directoryModeAfter = after.directoryMode;
        return result;
    }

    NSString *readBack = CSReadLink(linkPath);
    if (![readBack isEqualToString:target]) {
        [warnings addObject:[NSString stringWithFormat:@"写入后指向不符：预期 %@，实际 %@", target, readBack ?: @"（空）"]];
        CSRollbackSwitch(directory, linkName, backupName, madeIdentity, wasUnlocked, originalMode, warnings);
        CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
        CSOperationResult *result = CSMakeResult(NO, @"无法验证新符号链接，已尝试回滚", after);
        result.backupName = backupName;
        result.previousTarget = oldTarget;
        result.rollbackAttempted = YES;
        result.rollbackSucceeded = (after.linkKind == CSLinkKindSymbolicLink && [after.linkTarget isEqualToString:oldTarget]);
        result.warnings = warnings.copy;
        result.directoryModeBefore = originalMode;
        result.directoryModeAfter = after.directoryMode;
        return result;
    }

    CSPruneAutomaticBackups(directory, linkName, backupName, warnings);

    BOOL locked = NO;
    if (lockDirectory) {
        NSString *permissionError = nil;
        unsigned int currentMode = (wasUnlocked ? (originalMode & 0777) | S_IWUSR
                                                 : (originalMode & 0777));
        if (!CSSetDirectoryMode(directory, currentMode, &permissionError)) {
            [warnings addObject:[NSString stringWithFormat:@"切换成功，但未锁定 BundleLinks：当前访问通道无法验证之后能解锁（%@）", permissionError ?: @"unknown"]];
        } else if (CSSetDirectoryMode(directory, 0555, &permissionError)) {
            locked = YES;
        } else {
            [warnings addObject:[NSString stringWithFormat:@"切换成功，但锁定 BundleLinks 失败：%@", permissionError ?: @"unknown"]];
        }
    } else if (wasUnlocked) {
        NSString *permissionError = nil;
        if (!CSSetDirectoryMode(directory, originalMode & 0777, &permissionError)) {
            [warnings addObject:[NSString stringWithFormat:@"切换成功，但恢复目录权限失败：%@", permissionError ?: @"unknown"]];
        }
    }

    CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
    CSOperationResult *result = CSMakeResult(YES, [NSString stringWithFormat:@"已切换 %@ 的指向", linkName], after);
    result.backupName = backupName;
    result.previousTarget = oldTarget;
    result.resultingTarget = target;
    result.directoryModeBefore = originalMode;
    result.directoryModeAfter = after.directoryMode;
    result.lockedAfter = locked;
    result.warnings = warnings.copy;
    return result;
}

CSOperationResult *CSSwitchLink(NSString *directoryPath,
                                NSString *linkName,
                                NSString *target,
                                NSString *backupName,
                                BOOL lockDirectory)
{
    return CSSwitchLinkInternal(directoryPath, linkName, target, backupName, lockDirectory, NO);
}

static NSString *CSTargetPathResolution(NSArray<NSString *> *candidates, BOOL *outUnverified)
{
    if (outUnverified) *outUnverified = NO;
    NSMutableArray<NSString *> *valid = [NSMutableArray array];
    for (NSString *candidate in candidates) {
        if (![candidate isKindOfClass:NSString.class] || !CSValidPath(candidate)) continue;
        [valid addObject:candidate];
        struct stat candidateStat;
        if (CSLstat(candidate, &candidateStat)) return candidate;
    }
    if (!valid.count) return nil;

    NSString *parent = [valid[0] stringByDeletingLastPathComponent];
    NSString *listError = nil;
    NSArray<NSString *> *entries = wq_list(parent, &listError);
    if (entries) {
        for (NSString *candidate in valid) {
            if ([entries containsObject:candidate.lastPathComponent]) {
                if (outUnverified) *outUnverified = YES;
                return candidate;
            }
        }
        return nil;
    }
    struct stat parentStat;
    if (!CSLstat(parent, &parentStat) && errno == ENOENT) return nil;
    if (outUnverified) *outUnverified = YES;
    return valid[0];
}

NSString *CSTargetPathFromCandidates(NSArray<NSString *> *candidates)
{
    return CSTargetPathResolution(candidates, NULL);
}

CSOperationResult *CSSwitchLinkToCandidates(NSString *directoryPath,
                                            NSString *linkName,
                                            NSArray<NSString *> *targetCandidates,
                                            NSString *backupName,
                                            BOOL lockDirectory)
{
    NSString *directory = WQCanonicalVarPath(directoryPath ?: @"");
    if (!CSValidLinkName(linkName)) {
        return CSMakeResult(NO, @"不支持的卡槽链接名", CSInspectWorkspace(directory, CSCarrier1LinkName));
    }
    CSWorkspaceStatus *before = CSInspectWorkspace(directory, linkName);
    if (!before.accessReady) {
        return CSMakeResult(NO, before.accessError ?: @"没有 BundleLinks 的访问权限", before);
    }
    BOOL unverified = NO;
    NSString *resolved = CSTargetPathResolution(targetCandidates, &unverified);
    if (!resolved.length) {
        NSString *listed = targetCandidates.count ? [targetCandidates componentsJoinedByString:@"\n"] : @"（空）";
        return CSMakeResult(NO, [NSString stringWithFormat:@"找不到可用的目标 Carrier Bundle：\n%@", listed], before);
    }
    return CSSwitchLinkInternal(directory, linkName, resolved, backupName, lockDirectory, unverified);
}

CSOperationResult *CSSetBundleLinksLocked(NSString *directoryPath, BOOL locked, NSString *linkName)
{
    NSString *directory = WQCanonicalVarPath(directoryPath ?: @"");
    if (!CSValidLinkName(linkName)) linkName = CSCarrier1LinkName;
    CSWorkspaceStatus *before = CSInspectWorkspace(directory, linkName);
    if (!before.directoryExists) {
        return CSMakeResult(NO, @"找不到 BundleLinks 目录", before);
    }
    if (!before.accessReady) {
        return CSMakeResult(NO, before.accessError ?: @"没有 BundleLinks 的访问权限", before);
    }

    unsigned int currentMode = before.directoryMode & 0777;
    BOOL currentlyLocked = (currentMode & 0222) == 0;
    if (currentlyLocked == locked) {
        CSOperationResult *result = CSMakeResult(YES, locked ? @"BundleLinks 已经锁定" : @"BundleLinks 已经解锁", before);
        result.directoryModeBefore = currentMode;
        result.directoryModeAfter = currentMode;
        result.lockedAfter = locked;
        return result;
    }

    unsigned int targetMode = locked ? 0555 : (currentMode | S_IWUSR);
    NSString *error = nil;
    BOOL ok = CSSetDirectoryMode(directory, targetMode, &error);
    CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
    CSOperationResult *result = CSMakeResult(
        ok,
        ok ? (locked ? @"已锁定 BundleLinks（0555）" : @"已解锁 BundleLinks")
           : [NSString stringWithFormat:@"无法%@ BundleLinks：%@",
              locked ? @"锁定" : @"解锁", error ?: @"未知错误"],
        after);
    result.directoryModeBefore = currentMode;
    result.directoryModeAfter = after.directoryMode;
    result.lockedAfter = locked;
    return result;
}

CSOperationResult *CSRestoreBackup(NSString *directoryPath,
                                   NSString *linkName,
                                   NSString *backupName,
                                   unsigned int restoreDirectoryMode)
{
    NSString *directory = WQCanonicalVarPath(directoryPath ?: @"");
    NSMutableArray<NSString *> *warnings = [NSMutableArray array];
    if (!CSValidLinkName(linkName)) {
        return CSMakeResult(NO, @"不支持的卡槽链接名", CSInspectWorkspace(directory, CSCarrier1LinkName));
    }
    CSWorkspaceStatus *before = CSInspectWorkspace(directory, linkName);
    if (!before.accessReady) {
        return CSMakeResult(NO, before.accessError ?: @"没有 BundleLinks 的访问权限", before);
    }
    if (!CSValidBackupName(backupName)) {
        return CSMakeResult(NO, @"备份文件名无效", before);
    }

    NSString *backupPath = [directory stringByAppendingPathComponent:backupName];
    NSString *linkPath = [directory stringByAppendingPathComponent:linkName];
    NSString *originalBackupTarget = nil;
    for (CSBackupItem *item in before.backups) {
        if ([item.name isEqualToString:backupName]) {
            originalBackupTarget = item.target;
            break;
        }
    }
    if (!originalBackupTarget.length) {
        return CSMakeResult(NO, @"找不到这个备份，或它已经不是有效的符号链接", before);
    }

    struct stat backupStat;
    if (!CSLstat(backupPath, &backupStat) || !S_ISLNK(backupStat.st_mode)) {
        return CSMakeResult(NO, @"备份已不存在或不是符号链接", before);
    }
    NSDictionary<NSString *, NSNumber *> *backupIdentity = wq_identity_for_stat(&backupStat);

    unsigned int originalMode = before.directoryMode;
    unsigned int requestedMode = (restoreDirectoryMode & 0777) ?: 0755;
    BOOL wasUnlocked = (originalMode & S_IWUSR) == 0;
    if (wasUnlocked) {
        NSString *permissionError = nil;
        if (!CSSetDirectoryMode(directory, (originalMode & 0777) | S_IWUSR, &permissionError)) {
            return CSMakeResult(NO, [NSString stringWithFormat:@"无法临时解锁目录：%@", permissionError ?: @"unknown"], before);
        }
    }

    if (before.linkKind == CSLinkKindSymbolicLink && [before.linkTarget isEqualToString:originalBackupTarget]) {
        NSString *permissionError = nil;
        if (!CSSetDirectoryMode(directory, requestedMode, &permissionError)) {
            [warnings addObject:[NSString stringWithFormat:@"当前已指向该配置，但恢复目录权限失败：%@", permissionError ?: @"unknown"]];
        }
        CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
        CSOperationResult *result = CSMakeResult(YES, @"当前已经指向这个备份的配置", after);
        result.backupName = backupName;
        result.previousTarget = before.linkTarget;
        result.resultingTarget = before.linkTarget;
        result.directoryModeBefore = originalMode;
        result.directoryModeAfter = after.directoryMode;
        result.lockedAfter = after.directoryMode == 0555;
        result.warnings = warnings.copy;
        return result;
    }

    if (before.linkKind != CSLinkKindSymbolicLink && before.linkKind != CSLinkKindMissing) {
        if (wasUnlocked) CSSetDirectoryMode(directory, originalMode, NULL);
        return CSMakeResult(NO, [NSString stringWithFormat:@"当前 %@ 不是符号链接；为保护现有数据，未做修改", linkName], before);
    }

    NSString *savedName = nil;
    NSDictionary<NSString *, NSNumber *> *currentIdentity = nil;
    if (before.linkKind == CSLinkKindSymbolicLink) {
        struct stat currentStat;
        if (!CSLstat(linkPath, &currentStat)) {
            if (wasUnlocked) CSSetDirectoryMode(directory, originalMode, NULL);
            return CSMakeResult(NO, [NSString stringWithFormat:@"无法检查当前链接：%@", CSErrorText(errno)], before);
        }
        currentIdentity = wq_identity_for_stat(&currentStat);
        savedName = CSUniqueReplacementName(directory, linkName);
        NSString *error = nil;
        if (!wq_rename_expecting(linkPath, savedName, currentIdentity, &error)) {
            if (wasUnlocked) CSSetDirectoryMode(directory, originalMode, NULL);
            return CSMakeResult(NO, [NSString stringWithFormat:@"无法保存当前链接：%@", error ?: @"未知错误"], before);
        }
    }

    NSString *error = nil;
    if (!wq_rename_expecting(backupPath, linkName, backupIdentity, &error)) {
        if (savedName) {
            BOOL putBack = wq_rename_expecting([directory stringByAppendingPathComponent:savedName],
                                                linkName, currentIdentity, NULL);
            if (!putBack) [warnings addObject:@"恢复失败，且未能把当前链接放回原位"];
        }
        if (wasUnlocked) CSSetDirectoryMode(directory, originalMode, NULL);
        CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
        CSOperationResult *result = CSMakeResult(NO, [NSString stringWithFormat:@"无法恢复备份：%@", error ?: @"未知错误"], after);
        result.rollbackAttempted = YES;
        result.rollbackSucceeded = (after.linkKind == CSLinkKindSymbolicLink && [after.linkTarget isEqualToString:before.linkTarget]);
        result.warnings = warnings.copy;
        return result;
    }

    NSString *readBack = CSReadLink(linkPath);
    if (![readBack isEqualToString:originalBackupTarget]) {
        [warnings addObject:@"恢复后指向不符，正在尝试撤销"];
        BOOL backupBack = wq_rename_expecting(linkPath, backupName, nil, NULL);
        if (savedName) {
            BOOL currentBack = wq_rename_expecting([directory stringByAppendingPathComponent:savedName],
                                                    linkName, currentIdentity, NULL);
            if (!currentBack) [warnings addObject:@"恢复失败后未能放回原链接"];
        }
        if (!backupBack) [warnings addObject:@"恢复失败后未能放回备份"];
        if (wasUnlocked) CSSetDirectoryMode(directory, originalMode, NULL);
        CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
        CSOperationResult *result = CSMakeResult(NO, @"无法验证恢复后的符号链接", after);
        result.rollbackAttempted = YES;
        result.rollbackSucceeded = (after.linkKind == CSLinkKindSymbolicLink && [after.linkTarget isEqualToString:before.linkTarget]);
        result.warnings = warnings.copy;
        return result;
    }

    if (savedName) CSPruneAutomaticBackups(directory, linkName, savedName, warnings);

    NSString *permissionError = nil;
    if (!CSSetDirectoryMode(directory, requestedMode, &permissionError)) {
        [warnings addObject:[NSString stringWithFormat:@"恢复成功，但设置目录权限失败：%@", permissionError ?: @"unknown"]];
    }
    CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
    CSOperationResult *result = CSMakeResult(YES, @"已恢复备份的符号链接", after);
    result.backupName = backupName;
    result.previousTarget = before.linkTarget;
    result.resultingTarget = originalBackupTarget;
    result.savedCurrentAs = savedName;
    result.directoryModeBefore = originalMode;
    result.directoryModeAfter = after.directoryMode;
    result.lockedAfter = after.directoryMode == 0555;
    result.warnings = warnings.copy;
    return result;
}

CSOperationResult *CSDeleteBackups(NSString *directoryPath,
                                   NSString *linkName,
                                   NSArray<NSString *> *backupNames)
{
    NSString *directory = WQCanonicalVarPath(directoryPath ?: @"");
    if (!CSValidLinkName(linkName)) {
        return CSMakeResult(NO, @"不支持的卡槽链接名", CSInspectWorkspace(directory, CSCarrier1LinkName));
    }
    CSWorkspaceStatus *before = CSInspectWorkspace(directory, linkName);
    if (!before.accessReady) {
        return CSMakeResult(NO, before.accessError ?: @"没有 BundleLinks 的访问权限", before);
    }
    if (before.linkKind != CSLinkKindSymbolicLink) {
        return CSMakeResult(NO, [NSString stringWithFormat:@"当前 %@ 缺失或不是符号链接，请先恢复配置，再删除备份", linkName], before);
    }

    NSOrderedSet<NSString *> *names = [NSOrderedSet orderedSetWithArray:backupNames ?: @[]];
    if (!names.count) return CSMakeResult(NO, @"没有选择要删除的备份", before);
    NSSet<NSString *> *listed = [NSSet setWithArray:[before.backups valueForKey:@"name"]];
    for (NSString *name in names) {
        if (![listed containsObject:name]) {
            return CSMakeResult(NO, @"找不到这个备份，或它已经不是有效的符号链接；未删除任何备份", before);
        }
    }

    unsigned int originalMode = before.directoryMode;
    BOOL wasLocked = (originalMode & S_IWUSR) == 0;
    if (wasLocked) {
        NSString *permissionError = nil;
        if (!CSSetDirectoryMode(directory, (originalMode & 0777) | S_IWUSR, &permissionError)) {
            return CSMakeResult(NO, [NSString stringWithFormat:@"无法临时解锁目录：%@", permissionError ?: @"unknown"], before);
        }
    }

    NSUInteger deleted = 0;
    NSMutableArray<NSString *> *warnings = [NSMutableArray array];
    for (NSString *name in names) {
        NSString *path = [directory stringByAppendingPathComponent:name];
        NSString *error = nil;
        struct stat st;
        if (!CSLstat(path, &st)) {
            error = CSErrorText(errno);
        } else if (!S_ISLNK(st.st_mode)) {
            error = @"已经不是符号链接";
        } else if (wq_delete_expecting(path, wq_identity_for_stat(&st), &error)) {
            deleted++;
            continue;
        }
        [warnings addObject:[NSString stringWithFormat:@"%@ 未能删除：%@", name, error ?: @"unknown"]];
    }
    BOOL ok = deleted == names.count;

    if (wasLocked) {
        NSString *permissionError = nil;
        if (!CSSetDirectoryMode(directory, originalMode & 0777, &permissionError)) {
            [warnings addObject:[NSString stringWithFormat:@"恢复目录权限失败，BundleLinks 目前没有锁定：%@", permissionError ?: @"unknown"]];
        }
    }

    CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
    NSString *message = ok ? [NSString stringWithFormat:@"已删除 %lu 份备份", (unsigned long)deleted]
                           : [NSString stringWithFormat:@"已删除 %lu 份备份，%lu 份未能删除",
                              (unsigned long)deleted, (unsigned long)(names.count - deleted)];
    CSOperationResult *result = CSMakeResult(ok, message, after);
    result.directoryModeBefore = originalMode;
    result.directoryModeAfter = after.directoryMode;
    result.lockedAfter = (after.directoryMode & 0222) == 0;
    result.warnings = warnings.copy;
    return result;
}

CSResetResult *CSResetCarrierDirectories(NSArray<NSString *> *directories,
                                         NSString *statusDirectoryPath,
                                         NSString *linkName)
{
    CSResetResult *result = [CSResetResult new];
    NSMutableArray<NSString *> *cleared = [NSMutableArray array];
    NSMutableArray<NSString *> *warnings = [NSMutableArray array];
    NSString *statusDir = WQCanonicalVarPath(statusDirectoryPath ?: CSCarrierBundleLinksPath);
    if (!CSValidLinkName(linkName)) linkName = CSCarrier1LinkName;

    NSUInteger processed = 0;
    NSUInteger totalRemoved = 0;
    BOOL allOK = YES;

    for (NSString *rawDir in directories) {
        NSString *dir = WQCanonicalVarPath(rawDir ?: @"");
        if (!CSValidPath(dir)) {
            allOK = NO;
            [warnings addObject:[NSString stringWithFormat:@"路径无效：%@", rawDir ?: @"（空）"]];
            continue;
        }
        NSString *shortName = dir.lastPathComponent;
        wq_grant(dir);

        struct stat st;
        if (!CSLstat(dir, &st)) {
            if (errno == ENOENT) {
                processed++;
                [cleared addObject:[NSString stringWithFormat:@"%@（目录不存在，已跳过）", dir]];
                continue;
            }
            allOK = NO;
            [warnings addObject:[NSString stringWithFormat:@"无法读取 %@：%@", shortName, CSErrorText(errno)]];
            continue;
        }

        if (!S_ISDIR(st.st_mode)) {
            allOK = NO;
            [warnings addObject:[NSString stringWithFormat:@"%@ 不是目录，出于安全已跳过", shortName]];
            continue;
        }

        if ((st.st_mode & S_IWUSR) == 0) {
            NSString *unlockErr = nil;
            unsigned int writableMode = (unsigned int)((st.st_mode & 0777) | S_IWUSR);
            if (!CSSetDirectoryMode(dir, writableMode, &unlockErr)) {
                allOK = NO;
                [warnings addObject:[NSString stringWithFormat:@"无法解锁 %@：%@", shortName, unlockErr ?: @"权限不足"]];
                continue;
            }
        }

        NSString *listErr = nil;
        NSArray<NSString *> *beforeItems = wq_list(dir, &listErr);
        if (!beforeItems) {
            allOK = NO;
            [warnings addObject:[NSString stringWithFormat:@"无法列出 %@：%@", shortName, listErr ?: CSErrorText(errno)]];
            continue;
        }

        if (beforeItems.count > 0) {
            unsigned long long freed = 0;
            BOOL purged = wq_purge_contents(dir, &freed);
            NSArray<NSString *> *afterItems = wq_list(dir, NULL);
            NSUInteger remaining = afterItems ? afterItems.count : (purged ? 0 : beforeItems.count);
            NSUInteger removed = beforeItems.count >= remaining ? (beforeItems.count - remaining) : beforeItems.count;
            totalRemoved += removed;

            struct stat afterStat;
            BOOL dirIntact = CSLstat(dir, &afterStat) && S_ISDIR(afterStat.st_mode);
            if (!dirIntact) {
                allOK = NO;
                [warnings addObject:[NSString stringWithFormat:@"%@ 状态异常，请检查目录", shortName]];
                continue;
            }
            if (!purged || remaining > 0) {
                allOK = NO;
                [warnings addObject:[NSString stringWithFormat:@"%@ 仍有 %lu 项未能删除", shortName, (unsigned long)remaining]];
                continue;
            }
            processed++;
            [cleared addObject:[NSString stringWithFormat:@"%@（已清空 %lu 项）", dir, (unsigned long)removed]];
        } else {
            processed++;
            [cleared addObject:[NSString stringWithFormat:@"%@（本就为空）", dir]];
        }
    }

    result.ok = allOK;
    result.directoriesProcessed = processed;
    result.itemsRemoved = totalRemoved;
    result.clearedDirectories = cleared.copy;
    result.warnings = warnings.copy;
    result.status = CSInspectWorkspace(statusDir, linkName);
    if (allOK) {
        result.message = [NSString stringWithFormat:@"已清空 %lu 个运营商目录内的全部文件（共移除 %lu 项，3 个目录本身已保留并解锁为可写）。请立即重启 iPhone 使系统重建原厂配置。",
                          (unsigned long)processed, (unsigned long)totalRemoved];
    } else {
        result.message = [NSString stringWithFormat:@"部分目录未能完全清空（已移除 %lu 项），请检查沙盒访问权限后重试。",
                          (unsigned long)totalRemoved];
    }
    return result;
}

static BOOL CSIsNumericPLMNName(NSString *name)
{
    if (name.length < 5) return NO;
    for (NSUInteger i = 0; i < name.length; i++) {
        unichar c = [name characterAtIndex:i];
        if (c < '0' || c > '9') return NO;
    }
    return YES;
}

static BOOL CSValidBundleEntryName(NSString *name)
{
    if (![name isKindOfClass:NSString.class] || !name.length) return NO;
    if ([name hasPrefix:@"."]) return NO;
    if ([name containsString:@"/"] || [name rangeOfString:@"\0"].location != NSNotFound) return NO;
    if ([name isEqualToString:@"."] || [name isEqualToString:@".."]) return NO;
    return YES;
}

CSCarrierBundleEntry *_Nullable CSInspectCarrierBundleEntry(NSString *directoryPath, NSString *name)
{
    if (!CSValidPath(directoryPath) || ![name isKindOfClass:NSString.class]) return nil;
    NSString *trimmed = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!CSValidBundleEntryName(trimmed)) return nil;

    NSString *fullPath = [directoryPath stringByAppendingPathComponent:trimmed];
    CSCarrierBundleEntry *entry = [[CSCarrierBundleEntry alloc] init];
    entry.name = trimmed;
    entry.fullPath = fullPath;
    entry.isNumericPLMN = CSIsNumericPLMNName(trimmed);

    struct stat lst;
    if (lstat(fullPath.fileSystemRepresentation, &lst) != 0) {
        int err = errno;
        if (err == ENOENT || err == ENOTDIR) {
            entry.probeStatus = CSBundleProbeStatusMissing;
        } else if (CSIsDenied(err)) {
            struct stat parentStat;
            if (lstat(directoryPath.fileSystemRepresentation, &parentStat) != 0 && errno == ENOENT) {
                entry.probeStatus = CSBundleProbeStatusMissing;
            } else {
                entry.probeStatus = CSBundleProbeStatusUnverifiable;
            }
        } else {
            entry.probeStatus = CSBundleProbeStatusUnverifiable;
        }
        return entry;
    }

    BOOL isSymlink = S_ISLNK(lst.st_mode);
    entry.isSymlink = isSymlink;

    if (isSymlink) {
        char buf[PATH_MAX] = {0};
        ssize_t len = readlink(fullPath.fileSystemRepresentation, buf, sizeof(buf) - 1);
        if (len > 0 && (NSUInteger)len < sizeof(buf)) {
            NSString *rawLink = [[NSString alloc] initWithBytes:buf length:(NSUInteger)len encoding:NSUTF8StringEncoding];
            if (rawLink.length) {
                NSString *cleanLink = rawLink;
                while (cleanLink.length > 1 && [cleanLink hasSuffix:@"/"]) {
                    cleanLink = [cleanLink substringToIndex:cleanLink.length - 1];
                }
                NSString *base = cleanLink.lastPathComponent;
                if (base.length) entry.resolvedTarget = base;
            }
        }

        struct stat tst;
        if (stat(fullPath.fileSystemRepresentation, &tst) == 0) {
            entry.probeStatus = S_ISDIR(tst.st_mode) ? CSBundleProbeStatusExists : CSBundleProbeStatusMissing;
        } else if (CSIsDenied(errno)) {
            entry.probeStatus = CSBundleProbeStatusUnverifiable;
        } else {
            entry.probeStatus = CSBundleProbeStatusMissing;
        }
        return entry;
    }

    entry.probeStatus = S_ISDIR(lst.st_mode) ? CSBundleProbeStatusExists : CSBundleProbeStatusMissing;
    return entry;
}

NSString *CSDisplayNameForTarget(NSString *target)
{
    if (!target.length) return @"未知配置";
    NSString *trimmed = [target hasSuffix:@"/"] ? [target substringToIndex:target.length - 1] : target;
    NSString *name = trimmed.lastPathComponent;
    if ([name isEqualToString:@"46000"] || [name isEqualToString:@"46002"] ||
        [name isEqualToString:@"46004"] || [name isEqualToString:@"46007"] ||
        [name isEqualToString:@"46008"] || [name isEqualToString:@"CMCC_cn.bundle"]) return @"中国移动 CMCC";
    if ([name isEqualToString:@"45403"] || [name isEqualToString:@"45404"] ||
        [name isEqualToString:@"45405"] || [name isEqualToString:@"Hutchison_hk.bundle"]) return @"3 HK";
    if ([name isEqualToString:@"45400"] || [name isEqualToString:@"45402"] ||
        [name isEqualToString:@"45410"] || [name isEqualToString:@"45418"] ||
        [name isEqualToString:@"CSL_hk.bundle"]) return @"CSL";
    if ([name isEqualToString:@"45406"] || [name isEqualToString:@"45415"] ||
        [name isEqualToString:@"45417"] || [name isEqualToString:@"SmarTone_hk.bundle"]) return @"SmarTone";
    if ([name isEqualToString:@"45412"] || [name isEqualToString:@"45413"] ||
        [name isEqualToString:@"CMCC_hk.bundle"]) return @"CMHK";
    if ([name isEqualToString:@"45501"] || [name isEqualToString:@"45504"] ||
        [name isEqualToString:@"CTM_mo.bundle"]) return @"CTM";
    if ([name isEqualToString:@"45502"] || [name isEqualToString:@"45507"] ||
        [name isEqualToString:@"ChinaTelecom_mo.bundle"] || [name isEqualToString:@"CTMacau_mo.bundle"]) return @"CTMO";
    if ([name isEqualToString:@"46001"] || [name isEqualToString:@"46006"] ||
        [name isEqualToString:@"46009"] || [name isEqualToString:@"Unicom_cn.bundle"]) return @"中国联通";
    if ([name isEqualToString:@"46003"] || [name isEqualToString:@"46005"] ||
        [name isEqualToString:@"46011"] || [name isEqualToString:@"ChinaTelecom_cn.bundle"]) return @"中国电信";
    if ([name isEqualToString:@"46015"] || [name isEqualToString:@"CBN_cn.bundle"]) return @"中国广电";
    if ([name isEqualToString:@"315010"] || [name isEqualToString:@"NonPublicNetwork.bundle"]) return @"非公网络";
    return name.length ? name : trimmed;
}

#pragma mark - System Info Helpers

NSTimeInterval CSReadSystemBootTime(void)
{
    struct timeval boottime = {0};
    size_t size = sizeof(boottime);
    int mib[2] = {CTL_KERN, KERN_BOOTTIME};
    if (sysctl(mib, 2, &boottime, &size, NULL, 0) != 0) return 0;
    return (NSTimeInterval)boottime.tv_sec + (NSTimeInterval)boottime.tv_usec / 1000000.0;
}
