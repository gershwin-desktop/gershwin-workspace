/* FSNFunctions.h
 *  
 * Copyright (C) 2004-2016 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 *         Riccardo Mottola <rm@gnu.org>
 * Date: March 2004
 *
 * This file is part of the GNUstep FSNode framework
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 * 
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 * 
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
 */

#ifndef FSN_FUNCTIONS_H
#define FSN_FUNCTIONS_H

/* Some of the functions take or answer views and drag operations. */
#import <AppKit/AppKit.h>

@class FSNode;

enum GSFilenameExtensionDisplayMode {
    GSFilenameExtensionDisplayAll = 0,
    GSFilenameExtensionHidePackageExtensions = 1,
    GSFilenameExtensionHideAll = 2
};
typedef enum GSFilenameExtensionDisplayMode GSFilenameExtensionDisplayMode;

GSFilenameExtensionDisplayMode GSCurrentExtensionDisplayMode(void);

BOOL GSExtensionIsPackageExtension(NSString *extension);

BOOL GSFilenameExtensionIsNumeric(NSString *ext);

NSString *GSDisplayNameForFilename(NSString *filename, GSFilenameExtensionDisplayMode mode);

/* The display name once a file's own "hide extension" bit is taken into
 * account.  A global choice to show all extensions wins over the bit. */
NSString *GSDisplayNameForFilenameHidingExtension(NSString *filename, GSFilenameExtensionDisplayMode mode, BOOL extensionHidden);

/* The name a rename editor's text means, or nil when it leaves the file's
 * name as it is.  The editor shows the full name; text without any dot gets
 * the extension the display mode hides appended, so renaming "report" in a
 * mode that hides ".txt" keeps the type. */
NSString *GSRenamedFilename(NSString *editedText, NSString *currentName, GSFilenameExtensionDisplayMode mode);

NSString *GSFilenameHiddenExtension(NSString *filename, GSFilenameExtensionDisplayMode mode);

NSString *GSDirectoryDescriptionForPath(NSString *path);

NSString *path_separator(void);

BOOL isSubpathOfPath(NSString *p1, NSString *p2);

/* Whether any component of path starts with a dot, which hides it and
 * keeps it out of the metadata index. */
BOOL isDotFile(NSString *path);

/* Takes a lock shared between processes, waiting up to a second for a
 * live holder.  A lock older than twenty seconds belongs to a holder that
 * died without unlocking, so it is broken first. */
BOOL FSNLockDistributedLock(NSDistributedLock *lock);

/* The full paths of the bundles with the extension directly in directory;
 * empty when the folder does not exist. */
NSArray *FSNBundlesWithExtension(NSString *extension, NSString *directory);

/* The bundles with the extension in the Bundles folder of every Library. */
NSArray *FSNLibraryBundlesWithExtension(NSString *extension);

BOOL pathsAreOnSameVolume(NSString *path1, NSString *path2);

NSDragOperation dragOperationForCurrentModifierFlags(void);

/* The keys held with @p event, or @p previous for an event that carries
 * none (a timer tick, a window server notice).  +[NSEvent modifierFlags]
 * cannot tell: this AppKit leaves it at 0. */
NSUInteger FSNModifierFlagsAfterEvent(NSEvent *event, NSUInteger previous);

/* What a drop does for the held keys: Alternate copies, Command links, both
 * make an alias (a link, see FSNLinkDropCreatesAlias), none moves - unless
 * the destination decides otherwise, as across volumes. */
NSDragOperation FSNDragOperationForModifierFlags(NSUInteger flags);

/* Whether files dropped from fromPath into toPath have to stay where they
 * are: they cannot leave fromPath, or would go to another volume.  A drop
 * the keys ask nothing of copies them then, as it moves them otherwise. */
BOOL FSNDropMustCopy(NSString *fromPath, NSString *toPath);

/* Whether paths, all from one folder, can be put into the folder at
   folderPath: not into the folder they already are in, and not into one of
   them or anything inside one of them. */
BOOL FSNPathsCanGoIntoFolder(NSArray *paths, NSString *folderPath);

/* Whether paths coming from inside folder would land on a folder in it
   with the same name as one of them. */
BOOL FSNDropClashesWithSubfolder(FSNode *folder, NSArray *paths);

/* Whether paths, all from one folder, may be dropped into folder: they can
   go into it and land on no folder of their names. */
BOOL FSNPathsCanDropIntoFolder(NSArray *paths, FSNode *folder);

/* What a drop does that the held keys ask keysAsk of
 * (dragOperationForCurrentModifierFlags()): Option copies and Command links
 * in any case; no key moves, or copies when mustCopy. */
NSDragOperation FSNDropOperationForKeys(NSDragOperation keysAsk, BOOL mustCopy);

/* What a place offers to do with a drag, settled when the drag enters it
 * and kept until it leaves: the keys held may change on the way, the offer
 * does not. Before, each view kept a "must copy" flag that only the file
 * branch set, so a link or an image dragged in after a drag of files went
 * by what was left of that one. */
typedef enum {
  FSNDropRefused = 0,
  /* No key moves the files; Option copies, Command links. */
  FSNDropMovesUnlessAsked,
  /* The files have to stay where they are: no key copies them. */
  FSNDropCopiesUnlessAsked,
  /* A link turned into a location file, an image written to a device. */
  FSNDropAlwaysCopies,
  /* Items let go of where they already are. */
  FSNDropAlwaysMoves
} FSNDropOffer;

/* What a drop with offer does with the keys held now, keysAsk
 * (dragOperationForCurrentModifierFlags()). */
NSDragOperation FSNDropOperationForOffer(FSNDropOffer offer, NSDragOperation keysAsk);

/* What a folder offers the dragged paths, all from one folder: refused when
 * there are none or they may not go there. */
FSNDropOffer FSNFolderDropOffer(NSArray *paths, FSNode *folder);

/* Posts notification, GWFileSystemWillChangeNotification or
 * GWFileSystemDidChangeNotification, for the volume at path, which is
 * being or was mounted or unmounted (operation MountOperation or
 * UnmountOperation) in its parent folder.  marksUnmounted names it as the
 * unmounted volume, so what shows it closes. */
void FSNPostVolumeChange(NSString *notification, NSString *operation, NSString *path,
                         BOOL marksUnmounted);

/* The name a duplicate of name in dir gets: "name copy.ext", then
 * "name copy 2.ext" and on, never one taken in dir.  The words come from
 * the "%@ copy" and "%@ copy %lu" entries of strings, the bundle of the
 * application that shows the names. */
NSString *FSNNameForCopyOfName(NSString *name, NSString *dir, NSBundle *strings);

/* The file operation a link-flavoured drop should perform: a plain
 * Command drag creates a Unix symlink, Command+Alternate creates an
 * Alias record (issue #71). */
NSString *FSNLinkDropOperation(void);

/* The file operation a drop of items from sourceFolder runs for the
 * negotiated drag operation: items out of the Trash are put back, a move
 * moves, a link makes a link or an alias, anything else copies.  With no
 * sourceFolder the items are never put back. */
NSString *FSNFileOperationForDrop(NSString *sourceFolder, NSString *trashPath,
                                  NSDragOperation op);

/* The file operation a drop of paths into destination asks the desktop
 * application to run: the source is the folder of the first path and the
 * files are the names of all of them. */
NSDictionary *FSNDropOperationInfo(NSString *operation, NSArray *paths,
                                   NSString *destination);

/* Hands files dragged from another host's Workspace to app for copying into
 * destination and returns YES; returns NO when pb holds no such files. */
BOOL FSNConcludeRemoteDrop(id app, NSPasteboard *pb, NSString *destination);

/* The paths of the files dragged on pb: local files, or with acceptRemote
 * also files dragged from another host's Workspace.  nil when it holds
 * neither. */
NSArray *FSNDraggedPaths(NSPasteboard *pb, BOOL acceptRemote);

/* Has app put the files dropped from pb into destination, with the file
 * operation FSNFileOperationForDrop() picks for op. */
void FSNPerformDrop(id app, NSPasteboard *pb, NSString *destination, NSDragOperation op);

/* YES while Command+Alternate are held - the "make alias" drop modifier. */
BOOL FSNLinkDropCreatesAlias(void);

/* Copy of image with the link badge in the lower-left corner, as alias
 * files and symbolic links show it (+[FSNAliasIcon badgedImage:]); also
 * the drag image of drags that make an alias. */
NSImage *FSNLinkBadgedImage(NSImage *image);

/* Copy of image marked as a git repository.  The logo is drawn at half the
 * icon size, aspect-preserving, anchored toward the bottom using the golden
 * ratio and lifted a further 5% of the icon height.  The icon is left
 * unchanged except where the logo's OWN pixels are dark: those pixels are
 * darkened (per-pixel, proportional to the logo's luminance and opacity), so
 * the git wordmark reads as a subtle shadow on the icon with no hue shift.
 * Used to mark git-repository folders.  `logo` may be any size. */
NSImage *FSNGitBadgedImage(NSImage *image, NSImage *logo);

/* A picture fit to shape a window after (-[GSDisplayServer
 * restrictWindow:toImage:]): a bitmap as many pixels big as the picture is
 * in points times scale, every pixel either shown or not.  The window server
 * shapes a window pixel for pixel from the bitmap, and a window without a
 * compositor cannot show anything half transparent.  picture is drawn in
 * points; the result has the same size in points. */
NSImage *FSNShapeableImage(NSImage *picture, CGFloat scale);

/* A picture size points big, drawn by draw(info) in points at scale device
 * pixels per point, as a bitmap of the window's pixels in which every pixel
 * keeps its alpha: for a window that is not opaque and that a compositor
 * blends, so round edges stay smooth instead of being cut by a shape mask. */
NSImage *FSNDeviceImage(NSSize size, CGFloat scale, void (*draw)(void *info), void *info);

/* YES while a compositing manager blends windows, so a window that is not
 * opaque shows its own alpha rather than a shape mask. */
BOOL FSNCompositingManagerRunning(void);

/* Makes window, a borderless window not yet shown, a drag image to the X
 * server: override-redirect, so no window manager takes it over, and clear
 * until it is drawn in, so a compositor does not take it for an opaque
 * rectangle and draw a shadow around it while the icons in it are cut to
 * their shape. */
void FSNMakeDragImageWindow(NSWindow *window);

/* Posted (object = the node's path, an NSString) by a decoration delegate when
 * an asynchronously-computed badge count becomes available.  Icon views
 * observe this to refresh the red count badge without blocking on the work. */
extern NSString *FSNBadgeCountDidChangeNotification;

NSString *subtractFirstPartFromPath(NSString *path, NSString *firstpart);

NSComparisonResult compareWithExtType(id r1, id r2, void *context);

NSString *sizeDescription(unsigned long long size);

/* A size as Finder writes it in the size column: units of 1000, no fraction
 * for bytes and kilobytes, one decimal below 10 (and none when it would be
 * .0) for the larger ones.  The decimal separator is the given one, or the
 * current locale's when nil. */
NSString *FSNFinderSizeDescription(unsigned long long bytes, NSString *decimalSeparator);

/* A whole number with the thousands separator of the language (given, or the
 * current locale's when nil). */
NSString *FSNGroupedInteger(long long number, NSString *groupingSeparator);

/* The space a file takes on its disk (blocks used, which is what Finder lists
 * as its size), 0 when there is no such file.  Symbolic links are not followed. */
unsigned long long FSNAllocatedSizeOfPath(NSString *path);

/* Whether a file operation brings items into its destination that the
 * user then wants to see selected there: those pasted, dropped, duplicated
 * or put back, and the folder or file the user just made. */
BOOL FSNOperationSelectsArrivals(NSString *operation);

/* Whether the item an operation brings in is one the user just made and
 * names next: a new folder or file comes up with its name open for
 * typing. */
BOOL FSNOperationNamesArrival(NSString *operation);

/* Whether an operation takes its items out of its source folder. */
BOOL FSNOperationRemovesFromSource(NSString *operation);

/* Whether an operation puts items into its destination folder. */
BOOL FSNOperationAddsToDestination(NSString *operation);

/* What the operation of a file operation's info took out of the folder
 * and brought into it, as names in that folder; empty arrays when it did
 * neither. Returns whether the folder is the operation's source or
 * destination at all. A rename gives the item's old and new paths, and
 * items moved to the trash leave with the names in "origfiles". */
BOOL FSNOperationChangesInFolder(NSDictionary *info, NSString *folder,
                                 NSArray **removed, NSArray **arrived);

/* How far a document view inside a scroll view is scrolled: the distance of
 * the visible part's top left corner from the document's, whichever way the
 * view is flipped. */
NSPoint FSNScrollPositionOfView(NSView *view);

/* Scroll a document view so that its visible part starts at a position
 * FSNScrollPositionOfView gave, held inside the document. */
void FSNScrollViewToPosition(NSView *view, NSPoint position);

/* A name no item in the folder has: the name itself, else the name with
 * " 2", " 3" and so on after it, as copies are numbered.  For names
 * without an extension, such as a new folder's. */
NSString *FSNUnusedName(NSString *name, NSString *folder);

/* Text shortened to fit a width in the given attributes, an ellipsis in
 * place of what is left out: from its middle, so a name keeps its start and
 * its extension, or from its end, for text that reads from its start.  Text
 * that fits is returned as it is; with no room left at all, the ellipsis. */
NSString *FSNMiddleTruncatedString(NSString *text, NSDictionary *attributes, CGFloat width);
NSString *FSNEndTruncatedString(NSString *text, NSDictionary *attributes, CGFloat width);

/* A name as it is laid out under an icon on at most two lines: one line
 * when it fits the width, else broken after the last space, hyphen or
 * underscore that keeps the first line within the width (where the first
 * line is full when there is none), the second line shortened in its middle
 * when it is still too wide. */
NSArray *FSNTwoLineTitle(NSString *text, NSDictionary *attributes, CGFloat width);

/* How far below the first line of a name on two lines the second one is:
 * the font's size and a little, closer than the font's own line height,
 * so the two lines read as one name. */
CGFloat FSNWrappedLinePitch(NSFont *font);

/* The room on a name's plate above its capitals, and as much under its
 * baseline: the font's descent and a pixel, so descenders stay clear of
 * the plate's edge. */
CGFloat FSNNameCapMargin(NSFont *font);

/* How tall the plate behind one line of a name is: the capitals with
 * FSNNameCapMargin() above and below them. */
CGFloat FSNNamePlateHeight(NSFont *font);

/* The plate behind a line of a name laid out in the given rect: its top,
 * FSNNamePlateHeight() tall. top is the larger y unless flipped. */
NSRect FSNNamePlateRect(NSRect line, NSFont *font, BOOL flipped);

/* The room the selection plate behind a name leaves on either side of the
 * text, beyond the label's own margin, so the text clears its rounded
 * ends; for a plate a line of the given height tall. */
CGFloat FSNNamePlatePadding(CGFloat lineHeight);

/* Corners of a selection plate, top being the larger y. */
enum {
  FSNPlateTopLeft = 1,
  FSNPlateTopRight = 2,
  FSNPlateBottomLeft = 4,
  FSNPlateBottomRight = 8
};

/* A plate with fully rounded ends, the corners in square left square. */
NSBezierPath *FSNPlatePath(NSRect plate, NSUInteger square);

/* The corners of a plate, along the edge where it meets the plate of the
 * other line of a name (below it or above it), that are left square: those
 * that lie on the other plate, or reach past it by less than a rounded end
 * would take, so the two read as one, whichever line is the shorter. */
NSUInteger FSNPlateSquareCorners(NSRect plate, NSRect other, BOOL otherIsBelow);

/* The colors of a selected row in a list, in the active window or in
 * another one, which a selected icon's name stands on too, and of the
 * text on them. */
NSColor *FSNSelectionPlateColor(BOOL active);
NSColor *FSNSelectionPlateTextColor(BOOL active);

/* Whether the selection of a table, matrix or other view is lit in the
 * selection color rather than in grey: its window has the keys and the
 * view has them, or the field editing one of its items does. */
BOOL FSNSelectionIsActive(NSView *view);

double myrintf(double a);

/* YES when what path leads to, through links, is a file or a folder.
 * Anything else is not opened: reading a FIFO waits for a writer that may
 * never come, and a device or a socket is no document. */
BOOL FSNOpensContentsAtPath(NSString *path);

/* The one place that tells the user an item could not be opened. */
void FSNShowCannotOpenAlert(NSString *name);


/* Where a list row or a browser cell draws its icon of iconSize: at the
 * left of cellFrame, centered vertically. */
NSRect FSNIconRectInCellFrame(NSRect cellFrame, NSSize iconSize);

/* Files dropped onto the icon of the application `app`: opened by it, from
 * one place for every view that takes such a drop. */
void FSNOpenPathsWithApplication(NSArray *paths, FSNode *app);
void showAlertNoPermission(Class c, NSString *name);

/* The selection model's modifiers (FSNSelectionModel.h) for NSEvent flags,
 * so every view reads Shift, Command, Option and Control the same way. */
unsigned FSNSelectionModifiersFromEventFlags(NSUInteger flags);

/* Page Up and Page Down: scrolls "view" in its scroll view by one visible
 * height, up or down on screen whether or not it is flipped. Home and End:
 * scrolls to its top or bottom edge. Neither changes the selection, in
 * every kind of file view. */
void FSNScrollViewByPage(NSView *view, BOOL down);

void FSNScrollViewToEdge(NSView *view, BOOL top);

/* Control-click is the context menu, which a one-button mouse has no other
 * way to ask for: pops up the menu view gives for a right click at the
 * click's place. */
void FSNPopUpContextMenuForControlClick(NSView *view, NSEvent *click);

/* The application the views ask about the Trash, disks and file
 * operations: the object the DesktopApplicationName class gives for the
 * DesktopApplicationSelName class method, nil outside Workspace. */
id FSNDesktopApplication(void);

/* Icon-position coordinate conversion (single source of truth).
 *
 * DS_Store Iloc / FinderInfo fdLocation use top-left origin (y grows down);
 * GNUstep views use bottom-left origin (y grows up).  Both stored as icon
 * CENTER coordinates.  Conversion is symmetric about a reference height. */
/* The canonical iloc <-> view-center transform lives in FSNIconPlacement.h
 * (Foundation-only, co-located with the other placement geometry). */

@class NSColor;
@class NSEvent;
@class NSWindow;

/* Draw a Finder label-colour dot (drop shadow + filled oval + hairline
 * border) into the current graphics context at dotRect.  Single source for
 * the badge drawing that was duplicated across icon/list/browser/path/dock
 * cells; each caller still computes its own dotRect so placement/size are
 * unchanged.  No-op when color is nil. */
void FSNDrawLabelDot(NSRect dotRect, NSColor *color);

/* Where a label's dot goes on an icon drawn in "iconFrame": in its lower
 * right corner, half as large as a small icon so it does not hide it, and
 * at most ten points on a large one. "flipped" is the drawing view's, so
 * the bottom edge is found either way. */
NSRect FSNLabelDotRect(NSRect iconFrame, BOOL flipped);

/* The items of a menu that sets a file's label: None, then the seven
 * colors, in the order of the label numbers, each with its number as its
 * tag and a dot of its color in front of its name (None has an empty
 * space there).  The names
 * come from the application's strings table.  Every menu and pop-up that
 * sets a label lists these, so they all look and read the same. */
NSArray *FSNLabelMenuItems(SEL action, id target);

/* Hand the pages of freed heap memory back to the system.  Call it after
 * work that allocates a lot and frees it again (launch, walking a big
 * directory tree); it costs a few milliseconds, so not per event. */
void FSNReleaseFreedHeapMemory(void);

/* For a mouseDown: that has to find out whether the press becomes a drag:
 * takes the press's next mouse-up or mouse-dragged event off the window's
 * queue and returns it.  A mouse-up is put back first, where it was, so the
 * view's mouseUp: still gets it and in order. */
NSEvent *FSNNextMouseUpOrDraggedEvent(NSWindow *window);

/* Puts an event that a tracking loop took off the queue back at the head of
 * it, ahead of anything that arrived behind it. */
void FSNPutBackDequeuedEvent(NSWindow *window, NSEvent *event);

/* The date as Finder words it: "Today at 2:05 PM" / "Heute, 14:05" when
 * relative is YES and date is on today's or yesterday's day (local time zone)
 * relative to now, otherwise the short date and time of the language.  The
 * words and formats come from table when it has the key, else from the
 * framework's Localizable.strings.  The single source of date wording. */
NSString *FSNFinderDateDescription(NSDate *date, NSDate *now, BOOL relative,
                                   NSDictionary *table);

#endif // FSN_FUNCTIONS_H
