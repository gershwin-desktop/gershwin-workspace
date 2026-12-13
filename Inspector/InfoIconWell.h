/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class InfoIconWell;

/* The pasteboard type of an icon family as it is stored on disk, so an icon
 * copied from one Info window pastes into another without loss. */
extern NSString *const InfoIconFamilyPboardType;

@protocol InfoIconWellOwner
/* Whether the icon of the item may be changed now. */
- (BOOL)iconWellCanChangeIcon:(InfoIconWell *)well;
/* Gives the item the icon family, or its own icon again when nil. */
- (void)iconWell:(InfoIconWell *)well changeIconTo:(NSData *)icns;
@end

/* The icon at the top of an Info window.  A click selects it; then Copy
 * takes the icon, Paste gives the item a copied picture, icon or file's
 * icon, and Cut or the Delete key give the item its own icon back.  A
 * picture or file dropped on it is pasted. */
@interface InfoIconWell : NSImageView {
  NSString *_path;
  id<InfoIconWellOwner> _owner;
  BOOL _dropTarget;
}

/* The item shown; its custom icon is what Copy takes. */
- (void)setPath:(NSString *)path;
/* Not retained; it outlives the well. */
- (void)setOwner:(id<InfoIconWellOwner>)owner;

/* The icon family the pasteboard holds, made from whatever it has:
 * a family, a picture, or a file (an icns file, a picture file, or the icon
 * of any other file).  nil when there is nothing of the kind. */
+ (NSData *)iconFamilyFromPasteboard:(NSPasteboard *)pb;

/* Copy and Paste through the given pasteboard rather than the general one. */
- (void)copyToPasteboard:(NSPasteboard *)pb;
- (void)pasteFromPasteboard:(NSPasteboard *)pb;

- (void)copy:(id)sender;
- (void)cut:(id)sender;
- (void)paste:(id)sender;
- (void)delete:(id)sender;

@end
