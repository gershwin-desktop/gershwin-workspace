/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Outside previewers (Search.md S-LOOK-302, S-LOOK-303): the bundles of
 * Library/Previewers that make a picture for the file types they list.  The
 * preview and the thumbnail pipeline ask the same registry, and it has no
 * more dependencies than the bundle lookup, so the thumbnailer does not
 * need the preview views. */

#import <AppKit/AppKit.h>

/* The principal class of a bundle in Library/Previewers of any domain whose
 * Info.plist lists the file name extensions it serves under
 * GWPreviewExtensions.  It is asked on a worker thread, never the main one,
 * for a picture of the file no larger than size; an answer later than
 * GWPreviewPlugInLimit seconds, nil or an exception leaves the generic
 * preview or the type icon. */
@protocol GWPreviewPlugIn <NSObject>
- (NSImage *)previewImageForPath:(NSString *)path maximumSize:(NSSize)size;
@end

extern const NSTimeInterval GWPreviewPlugInLimit;

@interface GWPreviewPlugIns : NSObject
/* The outside previewer for a lower case file name extension, or nil.  The
 * user's domain is searched first; the first bundle that lists an extension
 * serves it.  Safe to call from any thread. */
+ (id<GWPreviewPlugIn>)plugInForExtension:(NSString *)extension;
/* The picture the previewer for the extension of path makes within the
 * limit, or nil.  Blocks for as long as the previewer takes: call it from a
 * worker. */
+ (NSImage *)imageOfPath:(NSString *)path maximumSize:(NSSize)size;
@end
