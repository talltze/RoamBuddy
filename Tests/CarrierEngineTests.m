#import <Foundation/Foundation.h>

#import "CarrierEngine.h"

#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static int failures = 0;
static int checks = 0;

#define CHECK(condition, message) do { \
    checks++; \
    if (!(condition)) { \
        failures++; \
        fprintf(stderr, "FAIL %s:%d — %s\n", __FILE__, __LINE__, message); \
    } \
} while (0)

static NSString *CSRealPath(NSString *path)
{
    char resolved[PATH_MAX];
    if (!realpath(path.fileSystemRepresentation, resolved)) return nil;
    return [NSString stringWithUTF8String:resolved];
}

static NSString *CSNewTestRoot(NSString *name)
{
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                      [NSString stringWithFormat:@"CarrierSwitchTests-%@-%@", name, NSUUID.UUID.UUIDString]];
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *real = CSRealPath(root);
    chmod(real.fileSystemRepresentation, 0755);
    return real;
}

static BOOL CSMakeDirectory(NSString *path)
{
    BOOL ok = [NSFileManager.defaultManager createDirectoryAtPath:path
                                      withIntermediateDirectories:YES attributes:nil error:nil];
    if (ok) chmod(path.fileSystemRepresentation, 0755);
    return ok;
}

static BOOL CSMakeSymlink(NSString *target, NSString *path)
{
    return symlink(target.fileSystemRepresentation, path.fileSystemRepresentation) == 0;
}

static BOOL CSPathIsSymlinkTo(NSString *path, NSString *expected)
{
    char buffer[PATH_MAX] = {0};
    ssize_t n = readlink(path.fileSystemRepresentation, buffer, sizeof(buffer) - 1);
    if (n <= 0) return NO;
    NSString *actual = [[NSString alloc] initWithBytes:buffer length:(NSUInteger)n encoding:NSUTF8StringEncoding];
    return [actual isEqualToString:expected];
}

typedef struct {
    NSString *root;
    NSString *links;
    NSString *original;
    NSString *cmcc;
    NSString *nonPublic;
} CSTestWorkspace;

static CSTestWorkspace CSCreateWorkspace(NSString *name)
{
    CSTestWorkspace w = {0};
    w.root = CSNewTestRoot(name);
    w.links = [w.root stringByAppendingPathComponent:@"BundleLinks"];
    CSMakeDirectory(w.links);
    chmod(w.links.fileSystemRepresentation, 0755);
    w.original = [w.root stringByAppendingPathComponent:@"45412"];
    w.cmcc = [w.root stringByAppendingPathComponent:@"46000"];
    w.nonPublic = [w.root stringByAppendingPathComponent:@"NonPublicNetwork.bundle"];
    CSMakeDirectory(w.original);
    CSMakeDirectory(w.cmcc);
    CSMakeDirectory(w.nonPublic);
    return w;
}

static void CSRemoveWorkspace(CSTestWorkspace w)
{
    chmod(w.links.fileSystemRepresentation, 0755);
    [NSFileManager.defaultManager removeItemAtPath:w.root error:nil];
}

static NSString *CSLinkPath(CSTestWorkspace w)
{
    return [w.links stringByAppendingPathComponent:@"Carrier1Bundle.bundle"];
}

static void CSTestInspectAndLockedSwitch(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"locked");
    NSString *link = CSLinkPath(w);
    CHECK(CSMakeSymlink(w.original, link), "initial symlink created");

    CSWorkspaceStatus *initial = CSInspectWorkspace(w.links, CSCarrier1LinkName);
    CHECK(initial.accessReady, "inspect: access ready");
    CHECK(initial.directoryMode == 0755, "inspect: initial directory mode 0755");
    CHECK(initial.linkKind == CSLinkKindSymbolicLink, "inspect: link kind is symbolic link");
    CHECK([initial.linkTarget isEqualToString:w.original], "inspect: initial link target");
    CHECK(initial.linkTargetExists && initial.linkTargetIsDirectory, "inspect: target exists and is a directory");
    CHECK(initial.backups.count == 0, "inspect: no backups before switching");

    NSString *backup = @"Carrier1Bundle.bundle.carrierswitch.test.bak";
    CSOperationResult *switched = CSSwitchLink(w.links, CSCarrier1LinkName, w.cmcc, backup, YES);
    CHECK(switched.ok, "switch: returns success");
    CHECK([switched.previousTarget isEqualToString:w.original], "switch: records previous target");
    CHECK([switched.resultingTarget isEqualToString:w.cmcc], "switch: records resulting target");
    CHECK(switched.lockedAfter, "switch: reports directory locked");
    CHECK(switched.directoryModeBefore == 0755, "switch: records mode before unlocking");
    CHECK(switched.directoryModeAfter == 0555, "switch: directory mode after is 0555");
    CHECK(switched.warnings.count == 0, "switch: no warnings");
    CHECK(CSPathIsSymlinkTo(link, w.cmcc), "switch: active link points to target");
    CHECK(CSPathIsSymlinkTo([w.links stringByAppendingPathComponent:backup], w.original),
          "switch: backup still points to the original target");

    CSWorkspaceStatus *after = switched.status;
    CHECK(after.accessReady, "after switch: directory remains readable");
    CHECK(after.directoryMode == 0555, "after switch: live directory is locked");
    CHECK([after.linkTarget isEqualToString:w.cmcc], "after switch: inspect sees new target");
    CHECK(after.backups.count == 1, "after switch: one backup listed");
    CHECK([after.backups.firstObject.name isEqualToString:backup], "after switch: backup name listed");
    CHECK([after.backups.firstObject.target isEqualToString:w.original], "after switch: backup target listed");

    CSOperationResult *restored = CSRestoreBackup(w.links, CSCarrier1LinkName, backup, 0755);
    CHECK(restored.ok, "restore: returns success");
    CHECK([restored.resultingTarget isEqualToString:w.original], "restore: resulting target is original");
    CHECK(CSPathIsSymlinkTo(link, w.original), "restore: active link points to original");
    CHECK(restored.directoryModeAfter == 0755, "restore: requested 0755 is applied");
    CHECK(restored.savedCurrentAs.length > 0, "restore: reports the saved current link");
    CHECK(CSPathIsSymlinkTo([w.links stringByAppendingPathComponent:restored.savedCurrentAs], w.cmcc),
          "restore: displaced link was kept");
    CHECK(![NSFileManager.defaultManager fileExistsAtPath:[w.links stringByAppendingPathComponent:backup]],
          "restore: backup name was consumed by the restored link");
    CHECK([NSFileManager.defaultManager fileExistsAtPath:link], "restore: active link exists");
    CHECK(restored.status.accessReady && restored.status.directoryMode == 0755,
          "restore: status refreshed after restore");

    CSRemoveWorkspace(w);
}

static void CSTestSwitchWithoutLock(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"nolock");
    NSString *link = CSLinkPath(w);
    CSMakeSymlink(w.original, link);
    NSString *backup = @"Carrier1Bundle.bundle.carrierswitch.first.bak";
    CSOperationResult *result = CSSwitchLink(w.links, CSCarrier1LinkName, w.nonPublic, backup, NO);
    CHECK(result.ok, "no-lock switch: success");
    CHECK(!result.lockedAfter, "no-lock switch: not locked");
    CHECK(result.directoryModeAfter == 0755, "no-lock switch: mode stayed 0755");
    CHECK(CSPathIsSymlinkTo(link, w.nonPublic), "no-lock switch: target changed");
    CSRemoveWorkspace(w);
}

static void CSTestMissingTargetLeavesLinkUntouched(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"missingtarget");
    NSString *link = CSLinkPath(w);
    CSMakeSymlink(w.original, link);
    NSString *missing = [w.root stringByAppendingPathComponent:@"does-not-exist"];
    CSOperationResult *result = CSSwitchLink(w.links, CSCarrier1LinkName, missing, @"Carrier1Bundle.bundle.carrierswitch.x.bak", YES);
    CHECK(!result.ok, "missing target: rejected");
    CHECK([result.message containsString:@"目标不存在"], "missing target: useful message");
    CHECK(CSPathIsSymlinkTo(link, w.original), "missing target: current link untouched");
    CHECK(result.status.backups.count == 0, "missing target: no backup created");
    CHECK(result.status.directoryMode == 0755, "missing target: mode untouched");
    CSRemoveWorkspace(w);
}

static void CSTestExistingBackupNameIsNotReplaced(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"collision");
    NSString *link = CSLinkPath(w);
    CSMakeSymlink(w.original, link);
    NSString *backup = @"Carrier1Bundle.bundle.carrierswitch.collision.bak";
    NSString *backupPath = [w.links stringByAppendingPathComponent:backup];
    [@"sentinel" writeToFile:backupPath atomically:NO encoding:NSUTF8StringEncoding error:nil];
    CSOperationResult *result = CSSwitchLink(w.links, CSCarrier1LinkName, w.cmcc, backup, YES);
    CHECK(!result.ok, "collision: switch rejected");
    CHECK([result.message containsString:@"备份文件名已存在"], "collision: useful message");
    CHECK(CSPathIsSymlinkTo(link, w.original), "collision: current link untouched");
    NSString *sentinel = [NSString stringWithContentsOfFile:backupPath encoding:NSUTF8StringEncoding error:nil];
    CHECK([sentinel isEqualToString:@"sentinel"], "collision: existing file not overwritten");
    CSRemoveWorkspace(w);
}

static void CSTestNonSymlinkLinkIsNotTouched(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"notlink");
    NSString *link = CSLinkPath(w);
    CSMakeDirectory(link);
    NSString *sentinel = [link stringByAppendingPathComponent:@"keep.txt"];
    [@"keep" writeToFile:sentinel atomically:NO encoding:NSUTF8StringEncoding error:nil];
    CSWorkspaceStatus *status = CSInspectWorkspace(w.links, CSCarrier1LinkName);
    CHECK(status.linkKind == CSLinkKindDirectory, "non-symlink: inspect reports directory");
    CSOperationResult *result = CSSwitchLink(w.links, CSCarrier1LinkName, w.cmcc, @"Carrier1Bundle.bundle.carrierswitch.n.bak", YES);
    CHECK(!result.ok, "non-symlink: switch rejected");
    CHECK([result.message containsString:@"不是符号链接"], "non-symlink: useful message");
    CHECK([NSFileManager.defaultManager fileExistsAtPath:sentinel], "non-symlink: folder contents preserved");
    CHECK(result.status.backups.count == 0, "non-symlink: no backup created");
    CSRemoveWorkspace(w);
}

static void CSTestMultipleSwitchesAndOriginalBackup(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"multiple");
    NSString *link = CSLinkPath(w);
    CSMakeSymlink(w.original, link);
    NSString *first = @"Carrier1Bundle.bundle.carrierswitch.one.bak";
    NSString *second = @"Carrier1Bundle.bundle.carrierswitch.two.bak";

    CSOperationResult *one = CSSwitchLink(w.links, CSCarrier1LinkName, w.cmcc, first, YES);
    CHECK(one.ok, "multiple: first switch success");
    CSOperationResult *two = CSSwitchLink(w.links, CSCarrier1LinkName, w.nonPublic, second, YES);
    CHECK(two.ok, "multiple: second switch success from locked directory");
    CHECK(two.directoryModeBefore == 0555, "multiple: before mode reports currently locked 0555");
    CHECK(two.directoryModeAfter == 0555, "multiple: locked again after second switch");
    CHECK(CSPathIsSymlinkTo(link, w.nonPublic), "multiple: current target is second target");
    CHECK(two.status.backups.count == 2, "multiple: both backups remain");
    CHECK(CSPathIsSymlinkTo([w.links stringByAppendingPathComponent:first], w.original),
          "multiple: first backup remains original");
    CHECK(CSPathIsSymlinkTo([w.links stringByAppendingPathComponent:second], w.cmcc),
          "multiple: second backup holds intermediate target");

    CSOperationResult *restored = CSRestoreBackup(w.links, CSCarrier1LinkName, first, 0755);
    CHECK(restored.ok, "multiple: restore original backup works");
    CHECK([restored.resultingTarget isEqualToString:w.original], "multiple: restored to original");
    CHECK(restored.directoryModeAfter == 0755, "multiple: directory unlocked after restore");
    CHECK(CSPathIsSymlinkTo([w.links stringByAppendingPathComponent:second], w.cmcc),
          "multiple: other backup still exists after restore");
    CSRemoveWorkspace(w);
}

static void CSTestManualBackupAndErrors(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"manual");
    NSString *link = CSLinkPath(w);
    CSMakeSymlink(w.cmcc, link);
    NSString *manualBackup = @"Carrier1Bundle.bundle.bak";
    CSMakeSymlink(w.original, [w.links stringByAppendingPathComponent:manualBackup]);

    CSWorkspaceStatus *status = CSInspectWorkspace(w.links, CSCarrier1LinkName);
    BOOL found = NO;
    for (CSBackupItem *item in status.backups) {
        if ([item.name isEqualToString:manualBackup] && [item.target isEqualToString:w.original]) found = YES;
    }
    CHECK(found, "manual: pre-existing .bak symlink is listed");
    CSOperationResult *restored = CSRestoreBackup(w.links, CSCarrier1LinkName, manualBackup, 0755);
    CHECK(restored.ok, "manual: restore from pre-existing .bak works");
    CHECK(CSPathIsSymlinkTo(link, w.original), "manual: active link now original");
    CHECK(restored.savedCurrentAs.length > 0, "manual: old active link kept");
    CHECK(CSPathIsSymlinkTo([w.links stringByAppendingPathComponent:restored.savedCurrentAs], w.cmcc),
          "manual: old active link points at CMCC");

    CSWorkspaceStatus *missingWorkspace = CSInspectWorkspace([w.root stringByAppendingPathComponent:@"none"], CSCarrier1LinkName);
    CHECK(!missingWorkspace.accessReady && !missingWorkspace.directoryExists,
          "missing workspace: reports unavailable");
    CHECK(missingWorkspace.accessError.length > 0, "missing workspace: has error text");

    CSOperationResult *badName = CSSwitchLink(w.links, CSCarrier1LinkName, w.cmcc, @"bad/name", NO);
    CHECK(!badName.ok, "invalid backup name: rejected");
    CSOperationResult *badTarget = CSSwitchLink(w.links, CSCarrier1LinkName, @"relative/target", @"Carrier1Bundle.bundle.cs.bad.bak", NO);
    CHECK(!badTarget.ok, "invalid target: rejected");
    CSOperationResult *unknownRestore = CSRestoreBackup(w.links, CSCarrier1LinkName, @"Carrier1Bundle.bundle.carrierswitch.nope.bak", 0755);
    CHECK(!unknownRestore.ok, "unknown backup: rejected");
    CSRemoveWorkspace(w);
}

static void CSTestDirectoryReadOnlyFailureRestoresMode(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"rollbackmode");
    NSString *link = CSLinkPath(w);
    CSMakeSymlink(w.original, link);
    chmod(w.links.fileSystemRepresentation, 0555);
    NSString *missing = [w.root stringByAppendingPathComponent:@"not-here"];
    CSOperationResult *result = CSSwitchLink(w.links, CSCarrier1LinkName, missing, @"Carrier1Bundle.bundle.carrierswitch.nope.bak", YES);
    CHECK(!result.ok, "rollback mode: missing target rejected");
    CHECK(result.status.directoryMode == 0555, "rollback mode: original 0555 remains");
    struct stat st;
    CHECK(lstat(w.links.fileSystemRepresentation, &st) == 0 && (st.st_mode & 0777) == 0555,
          "rollback mode: lstat sees 0555");
    CSRemoveWorkspace(w);
}

static void CSTestSecondSlotIsIndependent(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"slot2");
    NSString *link1 = CSLinkPath(w);
    NSString *link2 = [w.links stringByAppendingPathComponent:CSCarrier2LinkName];
    CSMakeSymlink(w.original, link1);
    CSMakeSymlink(w.nonPublic, link2);

    CSWorkspaceStatus *firstBefore = CSInspectWorkspace(w.links, CSCarrier1LinkName);
    CSWorkspaceStatus *secondBefore = CSInspectWorkspace(w.links, CSCarrier2LinkName);
    CHECK([firstBefore.linkName isEqualToString:CSCarrier1LinkName], "slot2: first slot reports its link name");
    CHECK([secondBefore.linkName isEqualToString:CSCarrier2LinkName], "slot2: second slot reports its link name");
    CHECK([secondBefore.linkTarget isEqualToString:w.nonPublic], "slot2: initial second target");
    CHECK(secondBefore.backups.count == 0, "slot2: no backups initially");

    NSString *backup2 = @"Carrier2Bundle.bundle.carrierswitch.slot2.bak";
    CSOperationResult *switched = CSSwitchLink(w.links, CSCarrier2LinkName, w.cmcc, backup2, YES);
    CHECK(switched.ok, "slot2: switch succeeds");
    CHECK(switched.directoryModeAfter == 0555, "slot2: shared directory locked");
    CHECK([switched.status.linkName isEqualToString:CSCarrier2LinkName], "slot2: post status is for slot2");
    CHECK(CSPathIsSymlinkTo(link1, w.original), "slot2: slot1 link is untouched");
    CHECK(CSPathIsSymlinkTo(link2, w.cmcc), "slot2: slot2 link points to new target");
    CHECK(CSPathIsSymlinkTo([w.links stringByAppendingPathComponent:backup2], w.nonPublic),
          "slot2: second-slot backup has original target");

    CSWorkspaceStatus *firstAfter = CSInspectWorkspace(w.links, CSCarrier1LinkName);
    CSWorkspaceStatus *secondAfter = CSInspectWorkspace(w.links, CSCarrier2LinkName);
    CHECK(firstAfter.backups.count == 0, "slot2: slot1 backup list excludes slot2 backups");
    CHECK(secondAfter.backups.count == 1, "slot2: slot2 sees its backup");
    CHECK([secondAfter.backups.firstObject.name isEqualToString:backup2], "slot2: listed backup name");
    CHECK(firstAfter.directoryMode == 0555, "slot2: slot1 status sees shared directory lock");
    CHECK([firstAfter.linkTarget isEqualToString:w.original], "slot2: slot1 target remains original");

    CSOperationResult *restored = CSRestoreBackup(w.links, CSCarrier2LinkName, backup2, 0755);
    CHECK(restored.ok, "slot2: restore succeeds");
    CHECK(CSPathIsSymlinkTo(link1, w.original), "slot2: restore leaves slot1 untouched");
    CHECK(CSPathIsSymlinkTo(link2, w.nonPublic), "slot2: second slot returned to original target");
    CHECK(restored.directoryModeAfter == 0755, "slot2: restore requested mode");
    CHECK([restored.status.linkName isEqualToString:CSCarrier2LinkName], "slot2: restore status is slot2");
    CHECK(restored.savedCurrentAs.length > 0, "slot2: displaced second-slot link stored");
    CHECK(CSPathIsSymlinkTo([w.links stringByAppendingPathComponent:restored.savedCurrentAs], w.cmcc),
          "slot2: displaced link still points to CMCC");
    CSRemoveWorkspace(w);
}

static void CSTestCandidateResolutionAndLinkValidation(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"candidates");
    NSString *link1 = CSLinkPath(w);
    CSMakeSymlink(w.original, link1);
    NSString *missing = [w.root stringByAppendingPathComponent:@"not-installed.bundle"];

    NSString *resolved = CSTargetPathFromCandidates(@[missing, w.nonPublic]);
    CHECK([resolved isEqualToString:w.nonPublic], "candidates: first existing path is selected");
    NSString *noResolved = CSTargetPathFromCandidates(@[missing, [w.root stringByAppendingPathComponent:@"also-missing"]]);
    CHECK(noResolved == nil, "candidates: nil when none exists");

    NSString *backup = @"Carrier1Bundle.bundle.carrierswitch.candidate.bak";
    CSOperationResult *result = CSSwitchLinkToCandidates(w.links, CSCarrier1LinkName,
                                                         @[missing, w.nonPublic], backup, NO);
    CHECK(result.ok, "candidates: switch uses the resolved candidate");
    CHECK(CSPathIsSymlinkTo(link1, w.nonPublic), "candidates: link points to resolved path");
    CHECK([result.resultingTarget isEqualToString:w.nonPublic], "candidates: result records resolved path");

    CSOperationResult *bad = CSSwitchLinkToCandidates(w.links, CSCarrier1LinkName,
                                                      @[missing], @"Carrier1Bundle.bundle.carrierswitch.none.bak", NO);
    CHECK(!bad.ok, "candidates: fails when no target path exists");
    CHECK([bad.message containsString:@"找不到可用的目标"], "candidates: useful failure message");
    CHECK(CSPathIsSymlinkTo(link1, w.nonPublic), "candidates: failed resolution leaves current link untouched");

    CSOperationResult *badLink = CSSwitchLink(w.links, @"Operator9Bundle.bundle", w.cmcc, backup, NO);
    CHECK(!badLink.ok, "link validation: unknown link name rejected");
    CSRemoveWorkspace(w);
}

static void CSTestUnverifiableTargetAllowsSwitch(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"unverifiable");
    NSString *link1 = CSLinkPath(w);
    CSMakeSymlink(w.original, link1);
    NSString *protectedDir = [w.root stringByAppendingPathComponent:@"protected"];
    CSMakeDirectory(protectedDir);
    NSString *hiddenTarget = [protectedDir stringByAppendingPathComponent:@"46000"];
    CSMakeDirectory(hiddenTarget);
    chmod(protectedDir.fileSystemRepresentation, 0);
    errno = 0;

    CSOperationResult *result = CSSwitchLinkToCandidates(
        w.links, CSCarrier1LinkName, @[hiddenTarget],
        @"Carrier1Bundle.bundle.carrierswitch.unverifiable.bak", NO);
    chmod(protectedDir.fileSystemRepresentation, 0755);

    CHECK(result.ok, "unverifiable: switch proceeds when system path cannot be inspected");
    CHECK(CSPathIsSymlinkTo(link1, hiddenTarget), "unverifiable: link points at the guide candidate");
    CHECK(result.warnings.count >= 1, "unverifiable: result carries a verification warning");
    CHECK(result.directoryModeAfter == 0755, "unverifiable: mode unchanged after non-locking switch");
    CSRemoveWorkspace(w);
}

static void CSTestManualLockToggle(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"locktoggle");
    CSMakeSymlink(w.original, CSLinkPath(w));
    chmod(w.links.fileSystemRepresentation, 0755);

    CSOperationResult *lock = CSSetBundleLinksLocked(w.links, YES, CSCarrier1LinkName);
    CHECK(lock.ok, "manual lock: succeeds");
    CHECK(lock.lockedAfter, "manual lock: result reports locked");
    CHECK((lock.directoryModeAfter & 0777) == 0555, "manual lock: directory mode becomes 0555");

    CSOperationResult *lockAgain = CSSetBundleLinksLocked(w.links, YES, CSCarrier1LinkName);
    CHECK(lockAgain.ok && (lockAgain.directoryModeAfter & 0777) == 0555,
          "manual lock: locking an already locked directory is a safe no-op");

    CSOperationResult *unlock = CSSetBundleLinksLocked(w.links, NO, CSCarrier1LinkName);
    CHECK(unlock.ok, "manual unlock: succeeds");
    CHECK((unlock.directoryModeAfter & 0777) == 0755, "manual unlock: owner write is restored without extra bits");

    CSOperationResult *switchAfterUnlock = CSSwitchLinkToCandidates(
        w.links, CSCarrier1LinkName, @[w.nonPublic],
        @"Carrier1Bundle.bundle.carrierswitch.manual-lock.bak", NO);
    CHECK(switchAfterUnlock.ok, "manual flow: switching works after unlocking");

    CSOperationResult *relock = CSSetBundleLinksLocked(w.links, YES, CSCarrier1LinkName);
    CHECK(relock.ok && (relock.directoryModeAfter & 0777) == 0555,
          "manual flow: directory can be locked again after switching");
    CHECK(CSPathIsSymlinkTo(CSLinkPath(w), w.nonPublic), "manual flow: lock toggle leaves the switched link intact");
    CSRemoveWorkspace(w);
}

static NSArray<NSString *> *CSBackupNames(CSTestWorkspace w, NSString *linkName)
{
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (CSBackupItem *item in CSInspectWorkspace(w.links, linkName).backups) [names addObject:item.name];
    return names;
}

static void CSTestOnlyNewestAutomaticBackupIsKept(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"prune");
    NSString *link1 = CSLinkPath(w);
    CSMakeSymlink(w.original, link1);
    CSMakeSymlink(w.original, [w.links stringByAppendingPathComponent:CSCarrier2LinkName]);
    NSString *first = @"Carrier1Bundle.bundle.carrierswitch-20261219-100000-AAAAAA.bak";
    NSString *second = @"Carrier1Bundle.bundle.carrierswitch-20261219-110000-BBBBBB.bak";
    NSString *third = @"Carrier1Bundle.bundle.carrierswitch-20261219-120000-CCCCCC.bak";
    NSString *slot2 = @"Carrier2Bundle.bundle.carrierswitch-20261219-100000-DDDDDD.bak";
    NSString *manual = @"Carrier1Bundle.bundle.bak";
    NSString *oldReplaced = @"Carrier1Bundle.bundle.carrierswitch.replaced-1700000000";
    NSString *regular = @"Carrier1Bundle.bundle.carrierswitch-notalink.bak";
    NSString *regularPath = [w.links stringByAppendingPathComponent:regular];
    CSMakeSymlink(w.nonPublic, [w.links stringByAppendingPathComponent:manual]);
    CSMakeSymlink(w.nonPublic, [w.links stringByAppendingPathComponent:oldReplaced]);
    [@"keep" writeToFile:regularPath atomically:NO encoding:NSUTF8StringEncoding error:nil];

    CHECK(CSSwitchLink(w.links, CSCarrier2LinkName, w.cmcc, slot2, NO).ok, "prune: slot2 switch");
    CHECK([CSBackupNames(w, CSCarrier1LinkName) containsObject:oldReplaced],
          "prune: slot2 switch leaves slot1 backups alone");

    CSOperationResult *one = CSSwitchLink(w.links, CSCarrier1LinkName, w.cmcc, first, YES);
    CHECK(one.ok && one.warnings.count == 0, "prune: first switch has no warnings");
    NSSet *expected = [NSSet setWithArray:@[first, manual]];
    CHECK([[NSSet setWithArray:CSBackupNames(w, CSCarrier1LinkName)] isEqualToSet:expected],
          "prune: older replaced link removed, manual backup kept");

    CSOperationResult *two = CSSwitchLink(w.links, CSCarrier1LinkName, w.nonPublic, second, YES);
    CHECK(two.ok && two.directoryModeAfter == 0555, "prune: works from a locked directory and locks again");
    expected = [NSSet setWithArray:@[second, manual]];
    CHECK([[NSSet setWithArray:CSBackupNames(w, CSCarrier1LinkName)] isEqualToSet:expected],
          "prune: only the newest automatic backup remains");
    CHECK(CSPathIsSymlinkTo([w.links stringByAppendingPathComponent:second], w.cmcc),
          "prune: newest backup holds the previous target");
    CHECK([NSFileManager.defaultManager fileExistsAtPath:w.original], "prune: backup target itself is untouched");

    NSString *missing = [w.root stringByAppendingPathComponent:@"missing"];
    CHECK(!CSSwitchLink(w.links, CSCarrier1LinkName, missing, third, YES).ok, "prune: failed switch rejected");
    CHECK([[NSSet setWithArray:CSBackupNames(w, CSCarrier1LinkName)] isEqualToSet:expected],
          "prune: failed switch removes nothing");

    CSOperationResult *restored = CSRestoreBackup(w.links, CSCarrier1LinkName, second, 0755);
    CHECK(restored.ok && restored.warnings.count == 0, "prune: restore succeeds");
    CHECK(CSPathIsSymlinkTo(link1, w.cmcc), "prune: restored target is live");
    expected = [NSSet setWithArray:@[restored.savedCurrentAs ?: @"", manual]];
    CHECK([[NSSet setWithArray:CSBackupNames(w, CSCarrier1LinkName)] isEqualToSet:expected],
          "prune: restore leaves one automatic backup");

    CSOperationResult *fromManual = CSRestoreBackup(w.links, CSCarrier1LinkName, manual, 0755);
    CHECK(fromManual.ok, "prune: restore from manual backup");
    CHECK([CSBackupNames(w, CSCarrier1LinkName) isEqualToArray:@[fromManual.savedCurrentAs ?: @""]],
          "prune: previous automatic backup replaced by the newest one");

    // With no live link there is no newer backup, so nothing may be removed.
    unlink(link1.fileSystemRepresentation);
    CSMakeSymlink(w.cmcc, [w.links stringByAppendingPathComponent:third]);
    CSOperationResult *fromMissing = CSRestoreBackup(w.links, CSCarrier1LinkName, third, 0755);
    CHECK(fromMissing.ok && !fromMissing.savedCurrentAs, "prune: restore into a missing link");
    CHECK([CSBackupNames(w, CSCarrier1LinkName) isEqualToArray:@[fromManual.savedCurrentAs ?: @""]],
          "prune: other backup survives when no newer one was made");

    CHECK([NSFileManager.defaultManager fileExistsAtPath:regularPath], "prune: non-symlink with a matching name is kept");
    CHECK([CSBackupNames(w, CSCarrier2LinkName) isEqualToArray:@[slot2]], "prune: slot2 backup is untouched");
    CSRemoveWorkspace(w);
}

static void CSTestDeleteBackups(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"delete");
    NSString *link1 = CSLinkPath(w);
    NSString *oldSwitch = @"Carrier1Bundle.bundle.carrierswitch-20261219-100000-AAAAAA.bak";
    NSString *oldRestore = @"Carrier1Bundle.bundle.carrierswitch.replaced-1700000000";
    NSString *manual = @"Carrier1Bundle.bundle.bak";
    NSString *slot2 = @"Carrier2Bundle.bundle.carrierswitch-20261219-100000-DDDDDD.bak";
    NSString *newest = @"Carrier1Bundle.bundle.carrierswitch-20261219-090000-EEEEEE.bak";
    NSString *regular = @"Carrier1Bundle.bundle.carrierswitch-notalink.bak";
    NSString *regularPath = [w.links stringByAppendingPathComponent:regular];
    CSMakeSymlink(w.cmcc, link1);
    CSMakeSymlink(w.cmcc, [w.links stringByAppendingPathComponent:CSCarrier2LinkName]);
    CSMakeSymlink(w.original, [w.links stringByAppendingPathComponent:oldSwitch]);
    CSMakeSymlink(w.nonPublic, [w.links stringByAppendingPathComponent:oldRestore]);
    CSMakeSymlink(w.original, [w.links stringByAppendingPathComponent:manual]);
    CSMakeSymlink(w.original, [w.links stringByAppendingPathComponent:slot2]);
    [@"keep" writeToFile:regularPath atomically:NO encoding:NSUTF8StringEncoding error:nil];

    // The newest backup is the one renamed last, whatever its name says.
    sleep(2);
    NSString *staging = [w.links stringByAppendingPathComponent:@"staging"];
    CSMakeSymlink(w.nonPublic, staging);
    rename(staging.fileSystemRepresentation,
           [w.links stringByAppendingPathComponent:newest].fileSystemRepresentation);
    NSArray<CSBackupItem *> *items = CSInspectWorkspace(w.links, CSCarrier1LinkName).backups;
    CHECK(items.count == 4 && [items.firstObject.name isEqualToString:newest], "delete: newest backup is listed first");
    for (CSBackupItem *item in items) {
        CHECK(item.automatic == ![item.name isEqualToString:manual], "delete: automatic flag");
    }

    NSSet *all = [NSSet setWithArray:@[oldSwitch, oldRestore, manual, newest]];
    NSArray<NSArray<NSString *> *> *rejected = @[
        @[], @[oldSwitch, slot2], @[oldSwitch, regular], @[CSCarrier1LinkName],
        @[@"../46000"], @[oldSwitch, @"Carrier1Bundle.bundle.carrierswitch-nope.bak"],
    ];
    for (NSArray<NSString *> *names in rejected) {
        CHECK(!CSDeleteBackups(w.links, CSCarrier1LinkName, names).ok, "delete: invalid selection rejected");
        CHECK([[NSSet setWithArray:CSBackupNames(w, CSCarrier1LinkName)] isEqualToSet:all],
              "delete: rejected selection removes nothing");
    }
    CHECK(!CSDeleteBackups(w.links, @"Operator1Bundle.bundle", @[oldSwitch]).ok, "delete: invalid slot link rejected");

    CSOperationResult *many = CSDeleteBackups(w.links, CSCarrier1LinkName, @[oldSwitch, oldRestore, oldSwitch]);
    CHECK(many.ok && many.warnings.count == 0, "delete: several old backups");
    CHECK([[NSSet setWithArray:CSBackupNames(w, CSCarrier1LinkName)] isEqualToSet:([NSSet setWithArray:@[newest, manual]])],
          "delete: only the selected backups are gone");
    CHECK(many.directoryModeAfter == 0755, "delete: open directory stays open");

    chmod(w.links.fileSystemRepresentation, 0555);
    CSOperationResult *locked = CSDeleteBackups(w.links, CSCarrier1LinkName, @[manual]);
    CHECK(locked.ok && locked.warnings.count == 0, "delete: works from a locked directory");
    CHECK(locked.directoryModeAfter == 0555 && locked.lockedAfter, "delete: directory is locked again");
    CHECK([CSBackupNames(w, CSCarrier1LinkName) isEqualToArray:@[newest]], "delete: manual backup removed on request");

    // Without a usable live link the backup is the only way back.
    chmod(w.links.fileSystemRepresentation, 0755);
    unlink(link1.fileSystemRepresentation);
    CHECK(!CSDeleteBackups(w.links, CSCarrier1LinkName, @[newest]).ok, "delete: refused while the live link is missing");
    CSMakeDirectory(link1);
    CHECK(!CSDeleteBackups(w.links, CSCarrier1LinkName, @[newest]).ok, "delete: refused while the live link is a folder");
    CHECK([CSBackupNames(w, CSCarrier1LinkName) isEqualToArray:@[newest]], "delete: last backup survives");
    rmdir(link1.fileSystemRepresentation);
    CSMakeSymlink(w.cmcc, link1);
    CHECK(CSDeleteBackups(w.links, CSCarrier1LinkName, @[newest]).ok, "delete: last backup can be removed");
    CHECK(CSBackupNames(w, CSCarrier1LinkName).count == 0, "delete: no backups left");

    CHECK(CSPathIsSymlinkTo(link1, w.cmcc), "delete: live link untouched");
    CHECK([NSFileManager.defaultManager fileExistsAtPath:w.original] &&
          [NSFileManager.defaultManager fileExistsAtPath:w.nonPublic], "delete: backup targets untouched");
    CHECK([NSFileManager.defaultManager fileExistsAtPath:regularPath], "delete: non-symlink untouched");
    CHECK([CSBackupNames(w, CSCarrier2LinkName) isEqualToArray:@[slot2]], "delete: slot2 backup untouched");
    CSRemoveWorkspace(w);
}

static void CSTestRealPLMNAndSystemInfo(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"realplmn");
    NSString *unicomRealBundle = [w.root stringByAppendingPathComponent:@"Unicom_cn.bundle"];
    NSString *plmn46009 = [w.root stringByAppendingPathComponent:@"46009"];
    NSString *plmn46011 = [w.root stringByAppendingPathComponent:@"46011"];
    CSMakeDirectory(unicomRealBundle);
    // Mirror real iOS layout where /System/Library/Carrier Bundles/iPhone/46009 is itself a symlink to Unicom_cn.bundle.
    CHECK(CSMakeSymlink(unicomRealBundle, plmn46009), "real plmn: nested 46009 symlink created");
    CSMakeDirectory(plmn46011);

    NSString *link1 = CSLinkPath(w);
    NSString *link2 = [w.links stringByAppendingPathComponent:CSCarrier2LinkName];
    CHECK(CSMakeSymlink(plmn46009, link1), "real plmn: slot1 symlink to 46009");
    CHECK(CSMakeSymlink(plmn46011, link2), "real plmn: slot2 symlink to 46011");

    CSWorkspaceStatus *s1 = CSInspectWorkspace(w.links, CSCarrier1LinkName);
    CSWorkspaceStatus *s2 = CSInspectWorkspace(w.links, CSCarrier2LinkName);
    CHECK([s1.linkTarget isEqualToString:plmn46009], "real plmn: slot1 preserves exact 46009 symlink target (no realpath collapse, no 46001 rewrite)");
    CHECK([s1.linkTarget.lastPathComponent isEqualToString:@"46009"], "real plmn: slot1 basename is literally 46009");
    CHECK([s2.linkTarget isEqualToString:plmn46011], "real plmn: slot2 preserves exact 46011 symlink target");
    CHECK([s2.linkTarget.lastPathComponent isEqualToString:@"46011"], "real plmn: slot2 basename is literally 46011");

    CHECK([CSDisplayNameForTarget(plmn46009) isEqualToString:@"中国联通"], "display name: 46009 maps to China Unicom");
    CHECK([CSDisplayNameForTarget(@"/System/Library/Carrier Bundles/iPhone/46001") isEqualToString:@"中国联通"], "display name: 46001 maps to China Unicom");
    CHECK([CSDisplayNameForTarget(@"/System/Library/Carrier Bundles/iPhone/46006") isEqualToString:@"中国联通"], "display name: 46006 maps to China Unicom");
    CHECK([CSDisplayNameForTarget(plmn46011) isEqualToString:@"中国电信"], "display name: 46011 maps to China Telecom");
    CHECK([CSDisplayNameForTarget(@"/System/Library/Carrier Bundles/iPhone/46000") isEqualToString:@"中国移动 CMCC"], "display name: 46000 maps to CMCC");
    CHECK([CSDisplayNameForTarget(@"/System/Library/Carrier Bundles/iPhone/46015") isEqualToString:@"中国广电"], "display name: 46015 maps to CBN");
    CHECK([CSDisplayNameForTarget(@"/System/Library/Carrier Bundles/iPhone/45412") isEqualToString:@"CMHK"], "display name: 45412 maps to CMHK");
    CHECK([CSDisplayNameForTarget(@"/System/Library/Carrier Bundles/iPhone/45501") isEqualToString:@"CTM"], "display name: 45501 maps to CTM");
    CHECK([CSNonPublicBundlePath.lastPathComponent isEqualToString:@"315010"], "nonPublic default target path uses 315010");
    CHECK([CSDisplayNameForTarget(CSNonPublicBundlePath) isEqualToString:@"非公网络"], "display name: 315010");
    CHECK([CSDisplayNameForTarget(CSNonPublicNamedBundlePath) isEqualToString:@"非公网络"], "display name: NonPublicNetwork.bundle");
    CHECK([CSDisplayNameForTarget(@"/System/Library/Carrier Bundles/iPhone/23433") isEqualToString:@"23433"], "display name: unknown PLMN returned verbatim");

    CHECK(CSReadSystemBootTime() > 1000000000.0, "system: kern.boottime readable");

    CSRemoveWorkspace(w);
}

static void CSTestResetAllCarrierDirectories(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"reset-all");
    NSString *prefs = [[w.root stringByAppendingPathComponent:@"Library"] stringByAppendingPathComponent:@"Preferences"];
    NSString *overlay = [w.root stringByAppendingPathComponent:@"Overlay"];
    NSString *missingDir = [w.root stringByAppendingPathComponent:@"NonExistentOverlay"];
    CSMakeDirectory(prefs);
    CSMakeDirectory(overlay);

    // Populate BundleLinks with symlinks & backup, then lock 0555
    NSString *link1 = [w.links stringByAppendingPathComponent:CSCarrier1LinkName];
    NSString *link2 = [w.links stringByAppendingPathComponent:CSCarrier2LinkName];
    NSString *bak = [w.links stringByAppendingPathComponent:@"Carrier1Bundle.bundle.carrierswitch.bak"];
    CHECK(CSMakeSymlink(w.original, link1), "reset-all: create link1");
    CHECK(CSMakeSymlink(w.nonPublic, link2), "reset-all: create link2");
    CHECK(CSMakeSymlink(w.cmcc, bak), "reset-all: create backup symlink");
    chmod(w.links.fileSystemRepresentation, 0555);

    // Populate Preferences with regular file and nested subdirectory
    NSString *prefFile = [prefs stringByAppendingPathComponent:@"com.apple.carrier.plist"];
    NSString *prefSub = [prefs stringByAppendingPathComponent:@"Nested"];
    CSMakeDirectory(prefSub);
    NSString *prefSubFile = [prefSub stringByAppendingPathComponent:@"inner.plist"];
    CHECK([@"a" writeToFile:prefFile atomically:YES encoding:NSUTF8StringEncoding error:nil], "reset-all: write pref file");
    CHECK([@"b" writeToFile:prefSubFile atomically:YES encoding:NSUTF8StringEncoding error:nil], "reset-all: write nested pref file");

    // Populate Overlay with cached plist
    NSString *overlayFile = [overlay stringByAppendingPathComponent:@"device+carrier+46001.plist"];
    CHECK([@"c" writeToFile:overlayFile atomically:YES encoding:NSUTF8StringEncoding error:nil], "reset-all: write overlay file");

    // Record directory inodes before reset to prove root directories themselves are preserved
    struct stat linksBefore, prefsBefore, overlayBefore;
    CHECK(lstat(w.links.fileSystemRepresentation, &linksBefore) == 0, "reset-all: stat links before");
    CHECK(lstat(prefs.fileSystemRepresentation, &prefsBefore) == 0, "reset-all: stat prefs before");
    CHECK(lstat(overlay.fileSystemRepresentation, &overlayBefore) == 0, "reset-all: stat overlay before");

    CSResetResult *res = CSResetCarrierDirectories(@[w.links, prefs, overlay, missingDir], w.links, CSCarrier1LinkName);
    CHECK(res.ok, "reset-all: operation succeeds");
    CHECK(res.directoriesProcessed == 4, "reset-all: all 4 directories processed (incl. missing skip)");
    CHECK(res.itemsRemoved == 6, "reset-all: removed 3 in BundleLinks + 2 top-level in Preferences + 1 in Overlay");
    CHECK(res.warnings.count == 0, "reset-all: zero warnings");

    // Root directories must still exist as directories with identical inodes
    struct stat linksAfter, prefsAfter, overlayAfter;
    CHECK(lstat(w.links.fileSystemRepresentation, &linksAfter) == 0 && S_ISDIR(linksAfter.st_mode), "reset-all: BundleLinks preserved");
    CHECK(linksAfter.st_ino == linksBefore.st_ino, "reset-all: BundleLinks same inode");
    CHECK((linksAfter.st_mode & S_IWUSR) != 0, "reset-all: BundleLinks unlocked and left writable");
    CHECK(lstat(prefs.fileSystemRepresentation, &prefsAfter) == 0 && S_ISDIR(prefsAfter.st_mode), "reset-all: Preferences preserved");
    CHECK(prefsAfter.st_ino == prefsBefore.st_ino, "reset-all: Preferences same inode");
    CHECK(lstat(overlay.fileSystemRepresentation, &overlayAfter) == 0 && S_ISDIR(overlayAfter.st_mode), "reset-all: Overlay preserved");
    CHECK(overlayAfter.st_ino == overlayBefore.st_ino, "reset-all: Overlay same inode");

    // Every directory must now be completely empty
    NSFileManager *fm = NSFileManager.defaultManager;
    CHECK([fm contentsOfDirectoryAtPath:w.links error:nil].count == 0, "reset-all: BundleLinks empty");
    CHECK([fm contentsOfDirectoryAtPath:prefs error:nil].count == 0, "reset-all: Preferences empty");
    CHECK([fm contentsOfDirectoryAtPath:overlay error:nil].count == 0, "reset-all: Overlay empty");

    // Symlink targets outside BundleLinks must remain completely untouched
    CHECK([fm fileExistsAtPath:w.original], "reset-all: external target 45412 untouched");
    CHECK([fm fileExistsAtPath:w.cmcc], "reset-all: external target 46000 untouched");
    CHECK([fm fileExistsAtPath:w.nonPublic], "reset-all: external target NonPublic untouched");

    CSRemoveWorkspace(w);
}

static void CSTestInspectManualCustomCarrierBundle(void)
{
    CSTestWorkspace w = CSCreateWorkspace(@"custom-bundles");
    NSString *sysDir = [w.root stringByAppendingPathComponent:@"SystemBundles"];
    CSMakeDirectory(sysDir);

    NSString *cmhkDir = [sysDir stringByAppendingPathComponent:@"CMCC_hk.bundle"];
    NSString *ctcnDir = [sysDir stringByAppendingPathComponent:@"ChinaTelecom_cn.bundle"];
    NSString *attDir = [sysDir stringByAppendingPathComponent:@"ATT_US.bundle"];
    CSMakeDirectory(cmhkDir);
    CSMakeDirectory(ctcnDir);
    CSMakeDirectory(attDir);

    // Numeric symlinks pointing to real bundle directories
    CHECK(CSMakeSymlink(@"CMCC_hk.bundle", [sysDir stringByAppendingPathComponent:@"45412"]), "custom: symlink 45412");
    CHECK(CSMakeSymlink(@"ChinaTelecom_cn.bundle", [sysDir stringByAppendingPathComponent:@"46003"]), "custom: symlink 46003");
    // Noise entries that MUST report Missing: broken symlink, regular file, hidden file
    CHECK(CSMakeSymlink(@"Missing_xx.bundle", [sysDir stringByAppendingPathComponent:@"99999"]), "custom: broken symlink 99999");
    CHECK([@"noise" writeToFile:[sysDir stringByAppendingPathComponent:@"README.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil], "custom: regular file noise");
    CHECK([@"hidden" writeToFile:[sysDir stringByAppendingPathComponent:@".DS_Store"] atomically:YES encoding:NSUTF8StringEncoding error:nil], "custom: hidden file noise");

    // Existing numeric symlink & .bundle dir
    CSCarrierBundleEntry *okCode = CSInspectCarrierBundleEntry(sysDir, @" 46003 ");
    CHECK(okCode != nil && okCode.probeStatus == CSBundleProbeStatusExists, "custom inspect: trims whitespace and confirms 46003 exists");
    CHECK([okCode.name isEqualToString:@"46003"] && okCode.isSymlink && okCode.isNumericPLMN, "custom inspect: 46003 metadata");
    CHECK([okCode.resolvedTarget isEqualToString:@"ChinaTelecom_cn.bundle"], "custom inspect: exposes symlink target");

    CSCarrierBundleEntry *okBundle = CSInspectCarrierBundleEntry(sysDir, @"ATT_US.bundle");
    CHECK(okBundle != nil && okBundle.probeStatus == CSBundleProbeStatusExists && !okBundle.isSymlink && !okBundle.isNumericPLMN, "custom inspect: finds .bundle dir");

    // Confirmed missing / non-directory / broken symlink
    CSCarrierBundleEntry *missingCode = CSInspectCarrierBundleEntry(sysDir, @"45599");
    CHECK(missingCode != nil && missingCode.probeStatus == CSBundleProbeStatusMissing, "custom inspect: reports Missing for absent entry");
    CSCarrierBundleEntry *brokenLink = CSInspectCarrierBundleEntry(sysDir, @"99999");
    CHECK(brokenLink != nil && brokenLink.probeStatus == CSBundleProbeStatusMissing, "custom inspect: reports Missing for broken symlink");
    CSCarrierBundleEntry *regularFile = CSInspectCarrierBundleEntry(sysDir, @"README.txt");
    CHECK(regularFile != nil && regularFile.probeStatus == CSBundleProbeStatusMissing, "custom inspect: reports Missing for regular file");

    // Invalid input syntax must return nil
    CHECK(CSInspectCarrierBundleEntry(sysDir, @"../SystemBundles") == nil, "custom inspect: rejects path traversal");
    CHECK(CSInspectCarrierBundleEntry(sysDir, @"460/03") == nil, "custom inspect: rejects slash in name");
    CHECK(CSInspectCarrierBundleEntry(sysDir, @".DS_Store") == nil, "custom inspect: rejects dotfile");
    CHECK(CSInspectCarrierBundleEntry(sysDir, @"   ") == nil, "custom inspect: rejects blank input");

    // Sandbox-denied parent directory (chmod 0000) must report Unverifiable so manual switch stays allowed
    NSString *sealedDir = [w.root stringByAppendingPathComponent:@"SealedSystemBundles"];
    CSMakeDirectory(sealedDir);
    CHECK(chmod(sealedDir.fileSystemRepresentation, 0000) == 0, "custom inspect: seal parent dir 0000");
    CSCarrierBundleEntry *unverifiable = CSInspectCarrierBundleEntry(sealedDir, @"45412");
    if (geteuid() != 0) {
        CHECK(unverifiable != nil && unverifiable.probeStatus == CSBundleProbeStatusUnverifiable, "custom inspect: EACCES returns Unverifiable instead of blocking manual input");
    } else {
        CHECK(unverifiable != nil, "custom inspect: root stat still returns valid entry");
    }
    chmod(sealedDir.fileSystemRepresentation, 0755);

    // HK/MO carrier display names
    CHECK([CSDisplayNameForTarget(@"/System/Library/Carrier Bundles/iPhone/45403") isEqualToString:@"3 HK"], "display name: 45403 -> 3 HK");
    CHECK([CSDisplayNameForTarget(@"/System/Library/Carrier Bundles/iPhone/45400") isEqualToString:@"CSL"], "display name: 45400 -> CSL");
    CHECK([CSDisplayNameForTarget(@"/System/Library/Carrier Bundles/iPhone/45406") isEqualToString:@"SmarTone"], "display name: 45406 -> SmarTone");
    CHECK([CSDisplayNameForTarget(@"/System/Library/Carrier Bundles/iPhone/45412") isEqualToString:@"CMHK"], "display name: 45412 -> CMHK");
    CHECK([CSDisplayNameForTarget(@"/System/Library/Carrier Bundles/iPhone/45501") isEqualToString:@"CTM"], "display name: 45501 -> CTM");
    CHECK([CSDisplayNameForTarget(@"/System/Library/Carrier Bundles/iPhone/45507") isEqualToString:@"CTMO"], "display name: 45507 -> CTMO");

    // End-to-end switch using the inspected custom entry's fullPath
    NSString *link1 = [w.links stringByAppendingPathComponent:CSCarrier1LinkName];
    CHECK(CSMakeSymlink(w.original, link1), "custom switch: initial link1");
    CSOperationResult *sw = CSSwitchLinkToCandidates(w.links, CSCarrier1LinkName, @[okCode.fullPath], @"Carrier1Bundle.bundle.carrierswitch-custom.bak", YES);
    CHECK(sw.ok && CSPathIsSymlinkTo(link1, okCode.fullPath), "custom switch: switched slot1 to custom entry");

    CSRemoveWorkspace(w);
}

int main(void)
{
    @autoreleasepool {
        CSTestInspectAndLockedSwitch();
        CSTestSwitchWithoutLock();
        CSTestMissingTargetLeavesLinkUntouched();
        CSTestExistingBackupNameIsNotReplaced();
        CSTestNonSymlinkLinkIsNotTouched();
        CSTestMultipleSwitchesAndOriginalBackup();
        CSTestManualBackupAndErrors();
        CSTestDirectoryReadOnlyFailureRestoresMode();
        CSTestSecondSlotIsIndependent();
        CSTestCandidateResolutionAndLinkValidation();
        CSTestUnverifiableTargetAllowsSwitch();
        CSTestManualLockToggle();
        CSTestOnlyNewestAutomaticBackupIsKept();
        CSTestDeleteBackups();
        CSTestRealPLMNAndSystemInfo();
        CSTestResetAllCarrierDirectories();
        CSTestInspectManualCustomCarrierBundle();
    }
    if (failures) {
        fprintf(stderr, "\n%d of %d checks failed\n", failures, checks);
        return 1;
    }
    printf("PASS: %d checks\n", checks);
    return 0;
}
