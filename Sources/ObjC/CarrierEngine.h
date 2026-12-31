#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString * const CSCarrierBundleLinksPath;
FOUNDATION_EXPORT NSString * const CSCarrierPreferencesPath;
FOUNDATION_EXPORT NSString * const CSCarrierOverlayPath;
FOUNDATION_EXPORT NSString * const CSSystemCarrierBundlesPath;
FOUNDATION_EXPORT NSString * const CSCarrier1LinkName;
FOUNDATION_EXPORT NSString * const CSCarrier2LinkName;

FOUNDATION_EXPORT NSString * const CSCMCCBundlePath;
FOUNDATION_EXPORT NSString * const CSCMCCNamedBundlePath;
FOUNDATION_EXPORT NSString * const CSCMHKBundlePath;
FOUNDATION_EXPORT NSString * const CSCMHKNamedBundlePath;
FOUNDATION_EXPORT NSString * const CSCTMBundlePath;
FOUNDATION_EXPORT NSString * const CSCTMNamedBundlePath;
FOUNDATION_EXPORT NSString * const CSUnicomBundlePath;
FOUNDATION_EXPORT NSString * const CSUnicomNamedBundlePath;
FOUNDATION_EXPORT NSString * const CSCTCNBundlePath;
FOUNDATION_EXPORT NSString * const CSCTCNNamedBundlePath;
FOUNDATION_EXPORT NSString * const CSCBNBundlePath;
FOUNDATION_EXPORT NSString * const CSCBNNamedBundlePath;
FOUNDATION_EXPORT NSString * const CSNonPublicBundlePath;
FOUNDATION_EXPORT NSString * const CSNonPublicNamedBundlePath;

typedef NS_ENUM(NSInteger, CSLinkKind) {
    CSLinkKindMissing = 0,
    CSLinkKindSymbolicLink,
    CSLinkKindDirectory,
    CSLinkKindRegularFile,
    CSLinkKindOther,
};

@interface CSBackupItem : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *target;
/// YES for names this app generates, NO for backups made by hand.
@property (nonatomic, assign) BOOL automatic;
/// When the link got its backup name (the inode change time).
@property (nonatomic, assign) time_t savedAt;
@end

@interface CSWorkspaceStatus : NSObject
@property (nonatomic, copy) NSString *directoryPath;
@property (nonatomic, assign) BOOL directoryExists;
@property (nonatomic, assign) BOOL directoryReadable;
@property (nonatomic, assign) BOOL accessReady;
@property (nonatomic, copy, nullable) NSString *accessError;
@property (nonatomic, copy) NSString *directoryModeString;
@property (nonatomic, assign) unsigned int directoryMode;
@property (nonatomic, assign) CSLinkKind linkKind;
@property (nonatomic, copy, nullable) NSString *linkTarget;
@property (nonatomic, assign) BOOL linkTargetExists;
@property (nonatomic, assign) BOOL linkTargetIsDirectory;
/// This slot's backup symlinks, newest first.
@property (nonatomic, copy) NSArray<CSBackupItem *> *backups;
@property (nonatomic, copy) NSString *hotdogStatus;
@property (nonatomic, assign) NSInteger hotdogCarrierState;
@property (nonatomic, assign) BOOL worseQueryAvailable;
@property (nonatomic, copy, nullable) NSString *appGroupIdentifier;
@property (nonatomic, copy) NSString *linkName;
@end

@interface CSOperationResult : NSObject
@property (nonatomic, assign) BOOL ok;
@property (nonatomic, copy) NSString *message;
@property (nonatomic, strong, nullable) CSWorkspaceStatus *status;
@property (nonatomic, copy, nullable) NSString *backupName;
@property (nonatomic, copy, nullable) NSString *previousTarget;
@property (nonatomic, copy, nullable) NSString *resultingTarget;
@property (nonatomic, assign) unsigned int directoryModeBefore;
@property (nonatomic, assign) unsigned int directoryModeAfter;
@property (nonatomic, assign) BOOL lockedAfter;
@property (nonatomic, assign) BOOL rollbackAttempted;
@property (nonatomic, assign) BOOL rollbackSucceeded;
@property (nonatomic, copy, nullable) NSString *savedCurrentAs;
@property (nonatomic, copy) NSArray<NSString *> *warnings;
@end

@interface CSResetResult : NSObject
@property (nonatomic, assign) BOOL ok;
@property (nonatomic, copy) NSString *message;
@property (nonatomic, assign) NSUInteger directoriesProcessed;
@property (nonatomic, assign) NSUInteger itemsRemoved;
@property (nonatomic, copy) NSArray<NSString *> *clearedDirectories;
@property (nonatomic, copy) NSArray<NSString *> *warnings;
@property (nonatomic, strong, nullable) CSWorkspaceStatus *status;
@end

typedef NS_ENUM(NSInteger, CSBundleProbeStatus) {
    CSBundleProbeStatusInvalid = 0,
    CSBundleProbeStatusExists,
    CSBundleProbeStatusUnverifiable,
    CSBundleProbeStatusMissing,
};

@interface CSCarrierBundleEntry : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *fullPath;
@property (nonatomic, assign) BOOL isSymlink;
@property (nonatomic, copy, nullable) NSString *resolvedTarget;
@property (nonatomic, assign) BOOL isNumericPLMN;
@property (nonatomic, assign) CSBundleProbeStatus probeStatus;
@end

#pragma mark - Core Symlink Engine

/// Reads one slot's live state (Carrier1Bundle.bundle or Carrier2Bundle.bundle)
/// without changing anything.
FOUNDATION_EXPORT CSWorkspaceStatus *CSInspectWorkspace(NSString *directoryPath,
                                                        NSString *linkName);

/// Backs up linkName, creates a symlink to target, verifies it, and optionally
/// removes every write bit from the BundleLinks directory. After a verified
/// switch only the newest automatic backup of this slot is kept.
FOUNDATION_EXPORT CSOperationResult *CSSwitchLink(NSString *directoryPath,
                                                   NSString *linkName,
                                                   NSString *target,
                                                   NSString *backupName,
                                                   BOOL lockDirectory);

/// Resolves the first existing candidate (numeric and named bundle layouts
/// vary between iOS releases) and switches to it.
FOUNDATION_EXPORT NSString *_Nullable CSTargetPathFromCandidates(NSArray<NSString *> *candidates);
FOUNDATION_EXPORT CSOperationResult *CSSwitchLinkToCandidates(NSString *directoryPath,
                                                               NSString *linkName,
                                                               NSArray<NSString *> *targetCandidates,
                                                               NSString *backupName,
                                                               BOOL lockDirectory);

/// Locks/unlocks just the BundleLinks directory (0555 / owner-writable).
FOUNDATION_EXPORT CSOperationResult *CSSetBundleLinksLocked(NSString *directoryPath,
                                                           BOOL locked,
                                                           NSString *linkName);

/// Restores one of the backup symlinks found by CSInspectWorkspace.
FOUNDATION_EXPORT CSOperationResult *CSRestoreBackup(NSString *directoryPath,
                                                     NSString *linkName,
                                                     NSString *backupName,
                                                     unsigned int restoreDirectoryMode);

/// Deletes the named backup symlinks of one slot, automatic or hand-made.
FOUNDATION_EXPORT CSOperationResult *CSDeleteBackups(NSString *directoryPath,
                                                     NSString *linkName,
                                                     NSArray<NSString *> *backupNames);

/// Removes every file, symlink, and subdirectory inside each listed directory
/// without deleting the directories themselves; unlocks read-only directories
/// first and leaves them writable so CommCenter can rebuild stock configs on reboot.
FOUNDATION_EXPORT CSResetResult *CSResetCarrierDirectories(NSArray<NSString *> *directories,
                                                           NSString *statusDirectoryPath,
                                                           NSString *linkName);

/// Validates and probes a single manually entered carrier bundle name inside
/// directoryPath using non-blocking direct POSIX lstat. Returns nil only when
/// the input syntax itself is invalid (blank, slash, dot-prefix, or traversal).
/// When the iOS App Sandbox denies lstat (EACCES/EPERM), returns an entry with
/// CSBundleProbeStatusUnverifiable so manual switching remains usable.
FOUNDATION_EXPORT CSCarrierBundleEntry *_Nullable CSInspectCarrierBundleEntry(NSString *directoryPath,
                                                                              NSString *name);

/// Human-readable description of a carrier path, used by the UI.
FOUNDATION_EXPORT NSString *CSDisplayNameForTarget(NSString *_Nullable target);

#pragma mark - Telephony & Device Diagnostics

/// Asks the private CoreTelephony subscription API for the SIM slot currently
/// providing cellular data. Keys: slot (1/2, or 0 when unknown), source, detail.
FOUNDATION_EXPORT NSDictionary<NSString *, id> *CSDetectActiveDataSlot(void);

/// System boot timestamp (Unix epoch seconds) from kern.boottime, or 0 on failure.
FOUNDATION_EXPORT NSTimeInterval CSReadSystemBootTime(void);

NS_ASSUME_NONNULL_END
