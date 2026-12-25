/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The pure parts of Look Inside (Search.md section 2): what kind of
 * preview a path gets, the one toggle rule of the panel, the stepping
 * through several items and the overview grid.  No window needed, so the
 * rules are unit tested headless (design note 2.6). */

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, GWPreviewKind) {
  GWPreviewKindNone = 0, /* nothing at the path */
  GWPreviewKindRichText,
  GWPreviewKindFolder,
  GWPreviewKindPDF,
  GWPreviewKindImage,
  GWPreviewKindAudio,
  GWPreviewKindVideo,
  GWPreviewKindText,
  GWPreviewKindGeneric
};

/* What the extension alone says: rich text, PDF, audio or video; None when
 * it says nothing.  No file is touched, so the main thread may ask
 * (S-LOOK-303). */
GWPreviewKind GWPreviewKindOfExtension(NSString *extension);

/* The decision of section 2.2, in its order.  imageExtensions are those
 * the system can decode (lower case); the first bytes of a file are read
 * only when no extension decides. */
GWPreviewKind GWPreviewKindOfPath(NSString *path, NSSet *imageExtensions);

/* Whether sample is text: no zero byte and no control byte other than
 * whitespace and escape; what is not UTF-8 shows as Latin-1 (S-LOOK-101). */
BOOL GWSampleIsText(NSData *sample);

/* What Space, Command-Y or the toolbar button do (S-LOOK-001). */
typedef NS_ENUM(NSInteger, GWLookInsideToggle) {
  GWLookInsideToggleNothing = 0,
  GWLookInsideToggleOpen,
  GWLookInsideToggleClose
};
GWLookInsideToggle GWLookInsideToggleFor(BOOL panelOpen, NSUInteger selectedCount);

/* The menu command differs from the key and the button in one thing: with
 * nothing selected and the panel closed it opens, on the folder itself
 * (S-LOOK-011). */
GWLookInsideToggle GWLookInsideMenuToggleFor(BOOL panelOpen);

/* The next index when stepping by step through count items, wrapping at
 * both ends (S-LOOK-007). */
NSUInteger GWLookInsideStep(NSUInteger index, NSInteger step, NSUInteger count);

/* The overview of count items in bounds (S-LOOK-007): square cells no
 * larger than 256, in reading order, the grid centered.  Answers the cell
 * rectangles in a y-down coordinate system. */
NSArray *GWLookInsideOverviewCells(NSUInteger count, NSSize bounds);

/* The content rectangle the panel opens at (S-LOOK-009): the stored size,
 * else 80 percent of the usable area; cut to the area, never below 420 by
 * 300 points, centered.  usable and the answer are device pixels; stored
 * is in points, as the toolkit reports a content size at scale. */
NSRect GWLookInsidePanelFrame(NSRect usable, NSSize stored, CGFloat scale);

/* S-LOOK-105, S-LOOK-303: the embedded cover art of an audio file from its
 * first bytes: the picture of an ID3v2 tag (2.2 to 2.4, the front cover
 * preferred) or of a FLAC picture block; nil when it has none. */
NSData *GWEmbeddedCoverArt(NSData *head);

/* How many first bytes of an audio file GWEmbeddedCoverArt looks at. */
extern const NSUInteger GWCoverArtHeadLength;
