/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_InfoWindowPreview - the Preview section of an Info window shows the
 * item's contents through the same provider as the column view's preview
 * column, and the item's icon for what the provider cannot show. */

#import "FSNBrowser.h"
#import "FSNPreviewProvider.h"
#import "InfoWindow.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* Shows a plain view for ".txt" files, nothing for any other. */
@interface FakeProvider : NSObject <FSNPreviewProvider> {
@public
  NSView *lastView;
}
@end

@implementation FakeProvider
- (NSView *)previewViewForPath:(NSString *)path frame:(NSRect)frame
{
  if ([[path pathExtension] isEqual:@"txt"] == NO) {
    return nil;
  }
  lastView = [[[NSView alloc] initWithFrame:frame] autorelease];
  return lastView;
}
@end

/* Whether view is in the window and shown there, its ancestors included. */
static BOOL shownIn(NSView *view, NSWindow *window)
{
  NSView *v;

  if (view == nil || [view window] != window) {
    return NO;
  }
  for (v = view; v != nil; v = [v superview]) {
    if ([v isHidden]) {
      return NO;
    }
  }
  return YES;
}

static NSImageView *iconViewIn(NSView *view)
{
  NSView *sub;

  if ([view isKindOfClass:[NSImageView class]] && [(NSImageView *)view image] != nil &&
      NSWidth([view frame]) >= 100 && shownIn(view, [view window])) {
    return (NSImageView *)view;
  }
  for (sub in [view subviews]) {
    NSImageView *found = iconViewIn(sub);

    if (found != nil) {
      return found;
    }
  }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_InfoPreview_%d", (int)getpid()]];
  NSString *text = [dir stringByAppendingPathComponent:@"Note.txt"];
  NSString *other = [dir stringByAppendingPathComponent:@"Data.bin"];
  FakeProvider *provider = [[FakeProvider new] autorelease];
  InfoWindow *info;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  [[NSUserDefaults standardUserDefaults]
      setObject:[NSArray arrayWithObjects:@"General", @"Preview", nil]
         forKey:@"InfoWindowOpenSections"];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"words" writeToFile:text atomically:NO];
  [@"bytes" writeToFile:other atomically:NO];
  [FSNBrowser setPreviewProvider:provider];

  info = [[InfoWindow alloc] initWithPath:text labelWriter:nil];
  [info refresh];
  PASS(shownIn(provider->lastView, [info window]), "a text's contents are shown as its preview");
  [info release];

  provider->lastView = nil;
  info = [[InfoWindow alloc] initWithPath:other labelWriter:nil];
  [info refresh];
  PASS(provider->lastView == nil && iconViewIn([[info window] contentView]) != nil,
       "what the provider cannot show is previewed by its icon");
  [info release];

  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
