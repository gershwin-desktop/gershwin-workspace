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

/* What a worker read of one item for its preview (S-LOOK-013, S-LOOK-204):
 * its kind and its content, so that the view is built on the main thread
 * without touching the file system, and built again for a new frame without
 * reading again. */
@interface GWPreparedPreview : NSObject
@property (nonatomic, readonly, copy) NSString *path;
@property (nonatomic, readonly) GWPreviewKind kind;
/* The picture (an image, or an outside previewer's), the text, the rich
 * text's data or file wrapper, or the PDF's pages; nil where the kind shows
 * icon and facts. */
@property (nonatomic, readonly, strong) id content;
/* A PDF whose first page only is in: the rest comes from
 * +preparedRestOfPreview:. */
@property (nonatomic, readonly) BOOL partial;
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
/* S-LOOK-013: reads path for its preview, the slow part of showing it.
 * Blocks: call it off the main thread.  Never nil: nothing at path is kind
 * None. */
+ (GWPreparedPreview *)preparePreviewOfPath:(NSString *)path;
/* A PDF's first pages, as many as a preview shows, where
 * +preparePreviewOfPath: read the first one only.  Blocks. */
+ (GWPreparedPreview *)preparedRestOfPreviewAtPath:(NSString *)path;
/* Prepares path on a worker, its rest when rest, and hands the result to
 * target's selector, which takes it, on the main thread.  The target is not
 * kept. */
+ (void)preparePreviewOfPath:(NSString *)path
                        rest:(BOOL)rest
                   forTarget:(id)target
                    selector:(SEL)selector;
/* The view of a prepared preview, built at once without reading the file;
 * nil for kind None only. */
+ (NSView *)viewForPreparedPreview:(GWPreparedPreview *)prepared
                             frame:(NSRect)frame
                             style:(GWPreviewStyle)style;
/* The preview of path; never nil for an existing path. */
+ (NSView *)viewForPath:(NSString *)path frame:(NSRect)frame style:(GWPreviewStyle)style;

@end

/* The titles of the facts the panel names beside their values, in order ("Contents" for a folder
 * only), and the side an icon may be drawn at: its own largest picture, as drawn larger it only
 * blurs (S-LOOK-107), but at most limit. */
NSArray *GWFactTitles(BOOL folder);
CGFloat GWIconDrawSide(NSImage *icon, CGFloat limit);
