/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Previews of one item (Search.md 2.2-2.4): one registry of generators
 * keyed by kind of preview, each making a view for a path in a given style
 * (S-LOOK-301).  The kind comes from the one decision function of
 * GWLookInsideModel, so the panel, the pane and the column agree.  A
 * preview that fails to build is logged and the generic preview shows
 * (S-LOOK-111). */

#import "GWPreviewPlugIns.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

typedef NS_ENUM(NSInteger, GWPreviewStyle) {
  GWPreviewStyleFull = 0, /* the panel */
  GWPreviewStyleCompact   /* the preview pane and column */
};

@protocol GWPreviewGenerator <NSObject>
/* A view showing path, sized to frame; built for one frame and never
 * resized: a new frame asks for a new view (S-LOOK-202). */
- (NSView *)viewForPath:(NSString *)path frame:(NSRect)frame style:(GWPreviewStyle)style;
@end

@interface GWLookInsidePreview : NSObject

/* The extensions the image class decodes, lower case. */
+ (NSSet *)imageExtensions;
/* The generator registered for kind, or the generic one. */
+ (id<GWPreviewGenerator>)generatorForKind:(GWPreviewKind)kind;
+ (void)registerGenerator:(id<GWPreviewGenerator>)generator forKind:(GWPreviewKind)kind;
/* The outside previewer for a file name extension, or nil. */
+ (id<GWPreviewPlugIn>)plugInForExtension:(NSString *)extension;
/* S-LOOK-103: the first 20 pages of a PDF as pictures, rendered by poppler's
 * pdftoppm; nil when the tool is absent or fails.  Blocks: call it off the
 * main thread. */
+ (NSArray *)pageImagesOfPDFAtPath:(NSString *)path;
/* S-LOOK-104: a representative frame of a video made by ffmpeg; nil when
 * the tool is absent or fails.  Blocks: call it off the main thread. */
+ (NSImage *)posterFrameOfVideoAtPath:(NSString *)path;
/* The preview of path; never nil for an existing path. */
+ (NSView *)viewForPath:(NSString *)path frame:(NSRect)frame style:(GWPreviewStyle)style;

@end

/* The titles of the facts the panel names beside their values, in order ("Contents" for a folder
 * only), and the side an icon may be drawn at: its own largest picture, as drawn larger it only
 * blurs (S-LOOK-107), but at most limit. */
NSArray *GWFactTitles(BOOL folder);
CGFloat GWIconDrawSide(NSImage *icon, CGFloat limit);
