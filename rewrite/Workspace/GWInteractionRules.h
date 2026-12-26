/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The decisions behind renaming questions, spring-loading, the drag
 * picture, the Dock's name labels and Open With, as plain functions with no
 * window or object state, so the unit tests can include this file (T-034). */

#import <AppKit/AppKit.h>
#import <GWPlatform/GWGeometry.h>
#import <GWPlatform/GWVolumes.h>

/* The questions a rename asks before it runs (S-CORE-081). */
typedef NS_OPTIONS(NSUInteger, GWRenameQuestion) {
  GWRenameQuestionNone = 0,
  GWRenameQuestionHidden = 1 << 0,         /* the new name starts with a dot */
  GWRenameQuestionExtension = 1 << 1,      /* the extension changed or went */
  GWRenameQuestionFolderExtension = 1 << 2 /* a plain folder got an extension */
};

/* The extension of a name, without its dot; "" when it has none.  A dot
 * at the start (a hidden name) or at the end begins no extension. */
NSString *GWNameExtension(NSString *name);
GWRenameQuestion GWRenameQuestionsFor(NSString *oldName, NSString *newName, BOOL plainFolder);
/* name with its extension replaced by extension ("" removes it). */
NSString *GWNameWithExtension(NSString *name, NSString *extension);

/* How long a click on a name waits before the rename starts (S-CORE-075):
 * the toolkit's double-click interval, or 0.5 seconds when it reports
 * none. */
NSTimeInterval GWRenameClickDelay(NSTimeInterval toolkitInterval);

/* Spring-loading (S-CORE-093, S-CORE-094). */
extern const NSTimeInterval GWSpringFlashStep;
enum { GWSpringFlashSteps = 4 };
/* The stored settings as they count: on unless switched off; the delay
 * clamped to 0.1 to 2.0, 0.5 when unset or unreadable. */
BOOL GWSpringEnabledFromValue(id value);
NSTimeInterval GWSpringDelayFromValue(id value);
/* Whether the folder is highlighted at a step of the flash before it opens. */
BOOL GWSpringFlashHighlighted(NSUInteger step);
/* YES when folder is one of the dragged paths or lies inside one. */
BOOL GWSpringPathIsDragged(NSString *folder, NSArray *dragged);
/* S-CORE-087: YES when every dragged path is in folder, so a drop on the
 * background of a view showing folder only moves the icons.  NO once the
 * drag's own window sprang open another folder (S-CORE-096). */
BOOL GWDragStaysInFolder(NSArray *paths, NSString *folder);

/* S-DESK-039: YES when path is the mount point of one of the mount table
 * entries (GWMountEntry); a disk is dragged as a whole, never moved. */
BOOL GWPathIsMountPoint(NSString *path, NSArray *entries);
/* YES when paths is not empty and every one is a mount point. */
BOOL GWPathsAreAllMountPoints(NSArray *paths, NSArray *entries);

/* YES when the user may write in folder. */
BOOL GWPathIsWritable(NSString *folder);
/* What a drop of paths onto the folder destination does with the keys of
 * modifiers held (S-CORE-088, S-DOCK-041): None when nothing is dragged,
 * the folder is not writable, is one of the items or inside one, or an
 * item is already there, or an item is a disk of mounts (S-DESK-039).  A drop on the Trash
 * (destinationIsTrash) moves whatever the keys.  Otherwise Move, unless an item cannot leave (its
 * folder is not writable or is on another volume): then Copy.  Option
 * copies, Command links, Command with Option links with Generic set. */
NSDragOperation GWFolderDropOperation(NSArray *paths, NSString *destination, NSUInteger modifiers,
                                      BOOL destinationIsTrash, NSArray *mounts);
/* The keys a drag of our own items is held with, told from the operations
 * the toolkit leaves its source: during a drag its events carry no flags, it
 * narrows the offer instead (Copy for Option, Link for Control, Generic for
 * Command).  Command with Option leaves Copy too, so commandDown is asked of
 * the keyboard then (S-CORE-088). */
NSUInteger GWDragModifiers(NSDragOperation sourceMask, BOOL commandDown);
/* What a view answers the toolkit for operation: the toolkit drops only what
 * its narrowed source mask shares with the answer, so an operation the mask
 * does not name (a Control move, a Command link) is answered with the mask;
 * the drop itself runs the real operation (S-CORE-088). */
NSDragOperation GWDragAnswer(NSDragOperation operation, NSDragOperation sourceMask);
/* The keys info is held with.  A drag from another program carries them in
 * the current event; one of ours only in the narrowed offer (S-CORE-088). */
NSUInteger GWModifiersOfDrag(id<NSDraggingInfo> info);
/* What a drop target answers the toolkit for operation, worked out with the
 * keys of GWModifiersOfDrag: a drag of ours gets GWDragAnswer. */
NSDragOperation GWAnswerForDrag(id<NSDraggingInfo> info, NSDragOperation operation);
/* The mount table (GWMountEntry) for mounts, read once per drag session:
 * the dragged paths do not change during a drag, so the many updates of one
 * drag (sequence is the dragging info's sequence number) share one reading
 * and the next drag reads anew. */
NSArray *GWMountsOfDragSession(NSInteger sequence);

/* S-ISO-005: YES when the drop is one disk image on a volume other than the
 * startup disk with neither Option nor Command held, so that the image rule
 * answers it also where the volume cannot take files. */
BOOL GWDropWritesImage(NSArray *paths, NSString *destination, NSUInteger modifiers,
                       NSArray *mounts);

/* The text of the alert about a volume pulled out (S-DESK-043) and of the
 * refusal to eject the startup disk, shown under name (S-DESK-035). */
NSString *GWRemovalWarningText(NSString *name);
NSString *GWRootEjectRefusalText(NSString *name);

/* The drag picture (S-CORE-085): at most this many icons are drawn, and
 * the picture is the union of their rectangles with a clear margin. */
enum { GWDragPictureIconLimit = 32 };
extern const CGFloat GWDragPictureMargin;
NSRect GWDragPictureFrame(NSArray *iconRects, CGFloat margin);

/* The Dock's name label (S-DOCK-056): the rectangle of the box of size
 * for a tile on a Dock at edge, gap away from the tile on the side that
 * faces the middle of the screen, kept inside screen. */
NSRect GWDockLabelBox(NSRect tile, NSSize size, GWScreenEdge edge, NSRect screen, CGFloat gap);

/* The per-file application binding in Finder's form (S-PREF-401): resource
 * 'usro' id 0, the length of the application's path as a big-endian 32-bit
 * number and then the path in UTF-8, padded with zeros to 1024 bytes. */
NSData *GWApplicationBindingResource(NSString *applicationPath);
NSString *GWApplicationInBindingResource(NSData *resource);

/* The applications of an Open With menu in order: the default first, the
 * others by name ignoring case, each once. */
NSArray *GWOpenWithOrder(NSArray *names, NSString *defaultName);

/* What Open With shows for an application: its name without ".app", and
 * nothing that marks the default, as in the old application. */
NSString *GWOpenWithMenuTitle(NSString *name);
/* The names of common that names also holds, in the order of common. */
NSArray *GWOpenWithCommonNames(NSArray *common, NSArray *names);
/* The absolute paths among paths in standard form, each once, in the order
 * first seen. */
NSArray *GWUniqueStandardPaths(NSArray *paths);
/* The user info of GWAppForExtensionDidChangeNotification. */
NSDictionary *GWAppForExtensionUserInfo(NSString *application, NSArray *extensions);

/* Runs of a rebuilding tool (the application list), one at a time and once
 * more when a request came in during a run, however many did (S-PREF-401).
 * Used on the main thread only. */
@interface GWRebuildGate : NSObject
/* YES when the caller starts a run now; NO when one is running, which then
 * repeats once. */
- (BOOL)requestRun;
/* The running run ended: YES when it is to run once more. */
- (BOOL)runFinished;
@end

/* Whether the application at path is unknown to the list (registeredPath is
 * where the list finds its name, nil when nowhere) or has an Info.plist
 * newer than the last rebuild (nil when there was none yet). */
BOOL GWApplicationListStale(NSString *registeredPath, NSString *path, NSDate *infoPlistDate,
                            NSDate *lastRebuild);

/* Whether paths dropped on the application open there: documents only, of
 * kinds it declares (a file without an extension is plain text), or any
 * document with Command and Option held (S-DOCK-042, S-CORE-088). */
BOOL GWApplicationTakesDroppedPaths(NSString *application, NSArray *paths, NSUInteger modifiers);
