/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The store of expensive images (Search.md 2.5): one folder of PNG files
 * of one pixel size and an index property list, `thumbnails.plist`, keyed
 * by source path (S-LOOK-401).  Every PNG carries the facts of its entry in
 * text chunks ahead of the image data, so the index can be rebuilt from
 * the files (S-LOOK-402).  An entry counts only while the stamp of its
 * source (modification time and size) is unchanged (S-LOOK-403).
 *
 * Only a writable store changes anything on disk (S-LOOK-407); index
 * changes are collected for a second and merged into the file under a
 * lock, so two processes never undo each other's entries.  Safe to call
 * from any thread. */

#import <Foundation/Foundation.h>

extern NSString *const GWThumbnailKindThumbnail;
extern NSString *const GWThumbnailKindIcon;
extern NSString *const GWThumbnailKindFailure;

/* Posted on the local center, on the main thread, after entries appear or
 * go; the info holds GWThumbnailCreatedKey and GWThumbnailDeletedKey
 * (arrays of source paths). */
extern NSString *const GWThumbnailsDidChangeNotification;
extern NSString *const GWThumbnailCreatedKey;
extern NSString *const GWThumbnailDeletedKey;

/* How long a source whose directory is missing is kept (removable media). */
extern const NSTimeInterval GWThumbnailMissingGrace;

/* The pixel box a thumbnail fits (512 points at scale 1). */
extern const NSUInteger GWThumbnailPixelSize;

@interface GWThumbnailStore : NSObject

/* ~/Library/Thumbnails, read-only until made writable; opened on first use. */
+ (instancetype)sharedStore;
- (instancetype)initWithFolder:(NSString *)folder writable:(BOOL)writable;

@property (nonatomic, readonly, copy) NSString *folder;
/* Only the application that owns the store writes it. */
@property (nonatomic, getter=isWritable) BOOL writable;
/* Seconds index changes are collected before one write; tests use 0. */
@property (nonatomic) NSTimeInterval writeDelay;

/* The stamp of a readable source, nil when it cannot be stamped or read:
 * such a source is never looked up or stored (S-LOOK-403). */
+ (NSDictionary *)stampOfPath:(NSString *)path;

/* The stored PNG of source when its entry still describes it. */
- (NSString *)imagePathForSource:(NSString *)source;
/* The source failed before with the same stamp (S-LOOK-405). */
- (BOOL)hasFailureForSource:(NSString *)source;

/* Stores png (any PNG) for source with its facts in text chunks; NO when
 * the store is read-only, the source unstampable or png no PNG. */
- (BOOL)storePNG:(NSData *)png forSource:(NSString *)source kind:(NSString *)kind;
- (void)recordFailureForSource:(NSString *)source;
/* Drops the entries of the paths and of everything below them, in one pass
 * over the store (S-LOOK-408). */
- (void)removeEntriesUnderPaths:(NSArray *)paths;

/* S-LOOK-408: one pass of the cleanup at time `now` (seconds since 1970).
 * Drops entries whose source is gone or changed, deletes PNG files no entry
 * names (adopting one whose text still describes a live source), and
 * answers how many entries were dropped.  A source whose directory is
 * missing is dropped only after GWThumbnailMissingGrace seconds of being
 * missing.  Only the store's PNG files are touched.  Does file I/O: never
 * on the main thread. */
- (NSUInteger)cleanupAtTime:(NSTimeInterval)now;
/* Runs the cleanup on a low-priority thread, first after `delay` seconds
 * and then every `interval`; the clock decides `now` (default: the real
 * time).  Tests pass short times and their own clock. */
- (void)startCleanupAfter:(NSTimeInterval)delay interval:(NSTimeInterval)interval;
- (void)stopCleanup;
@property (nonatomic, copy) NSTimeInterval (^clock)(void);

/* S-LOOK-410: moves the pictures an earlier build of this application
 * left in the freedesktop layout under cacheFolder (~/.cache/thumbnails)
 * into the store, and deletes them there; pictures of other programs are
 * left alone and an entry the store has wins.  Answers how many entries
 * were adopted.  Does file I/O: never on the main thread. */
- (NSUInteger)migrateFreedesktopFolder:(NSString *)cacheFolder;

/* S-LOOK-411: what the store knows of an executable at path, valid while
 * its stamp is unchanged. */
typedef NS_ENUM(NSInteger, GWAppImageVerdict) {
  GWAppImageUnknown = 0, /* not looked at yet, or changed since */
  GWAppImageNot,
  GWAppImageWithoutIcon,
  GWAppImageWithIcon, /* imagePathForSource: has it */
  GWAppImageBroken    /* recorded as failed: not opened again */
};
- (GWAppImageVerdict)appImageVerdictForPath:(NSString *)path;
/* Records the verdict after a look at the file; an icon is stored with
 * storePNG:forSource:kind: and GWThumbnailKindIcon instead. */
- (void)recordAppImageVerdict:(BOOL)isAppImage broken:(BOOL)broken forPath:(NSString *)path;

/* Writes waiting index changes now (at quit, S-LOOK-407). */
- (void)flush;

/* The index as on disk merged with changes not yet written. */
- (NSDictionary *)entries;

@end

/* Whether the head of a file is an AppImage's: ELF with the AppImage
 * magic (S-LOOK-411). */
BOOL GWIsAppImageHead(NSData *head);
/* Where the file system image of a type 2 AppImage starts: the end of
 * the ELF section headers; 0 when head (the first 64 bytes or more) is no
 * ELF file. */
unsigned long long GWAppImagePayloadOffset(NSData *head);

/* PNG helpers (S-LOOK-402, S-LOOK-404). */
/* png with its text chunks replaced by text, inserted ahead of the first
 * image data chunk; nil when png is no PNG. */
NSData *GWPNGWithText(NSData *png, NSDictionary *text);
/* The text chunks ahead of the image data. */
NSDictionary *GWPNGText(NSData *png);
/* Pixel size from the head of a PNG, GIF, JPEG or BMP file; NO when the
 * format is not one of these or the head is cut short. */
BOOL GWImageHeadSize(NSData *head, NSUInteger *width, NSUInteger *height);

/* A handle on path when it is a regular file, else nil: a pipe or device
 * named like a picture would block its reader forever (Q-A-0276). */
NSFileHandle *GWRegularFileHandle(NSString *path);
