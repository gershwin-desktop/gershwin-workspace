/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The name of the one selected icon is drawn by a label view of its own,
 * over the icon.  An icon dragged away stays hidden while its file moves -
 * or while the move waits for the user to authenticate - and its label has
 * to stay hidden with it: a name left standing alone on the empty spot,
 * shown again when the view next placed its label, looked like a broken
 * icon. */

#import "FSNIcon.h"
#import "FSNIconsView.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* The view tells its desktop application what is selected. */
@interface FakeDesktop : NSObject
+ (id)sharedFake;
- (void)selectionChanged:(NSArray *)newsel;
@end

@implementation FakeDesktop
+ (id)sharedFake
{
  static id shared;

  if (shared == nil) {
    shared = [self new];
  }
  return shared;
}
- (void)selectionChanged:(NSArray *)newsel
{
}
@end

/* The label view, when the view shows one. */
static NSView *shownLabel(FSNIconsView *view)
{
  NSArray *subviews = [view subviews];
  NSUInteger i;

  for (i = 0; i < [subviews count]; i++) {
    NSView *sub = [subviews objectAtIndex:i];

    if ([sub isKindOfClass:[FSNIconNameEditor class]]) {
      return [sub isHidden] ? nil : sub;
    }
  }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir;
  NSString *file;
  FSNIconsView *view;
  FSNIcon *icon;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [[NSUserDefaults standardUserDefaults] setObject:@"FakeDesktop" forKey:@"DesktopApplicationName"];
  [[NSUserDefaults standardUserDefaults] setObject:@"sharedFake"
                                            forKey:@"DesktopApplicationSelName"];
  [NSApplication sharedApplication];

  dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNIconsViewHiddenLabel_%d",
                                                                (int)getpid()]];
  file = [dir stringByAppendingPathComponent:@"a.txt"];
  [fm removeFileAtPath:dir handler:nil];
  [fm createDirectoryAtPath:dir attributes:nil];
  [[NSData data] writeToFile:file atomically:NO];

  /* -init (not -initWithFrame:) sets up the label font. */
  view = [[FSNIconsView alloc] init];
  [view setFrame:NSMakeRect(0, 0, 600, 400)];
  [view showContentsOfNode:[FSNode nodeWithPath:dir]];
  [view selectRepsOfPaths:[NSArray arrayWithObject:file]];
  [view updateNameEditor];
  icon = [[view icons] objectAtIndex:0];
  PASS(shownLabel(view) != nil, "the selected icon's name is shown by the label view");

  [view setRep:icon hiddenForFlight:YES];
  PASS(shownLabel(view) == nil, "an icon hidden for a drag hides its label too");

  [view stopRepNameEditing];
  [view updateNameEditor];
  PASS([icon isHidden], "the icon stays hidden while its file moves");
  PASS(shownLabel(view) == nil, "and the label placed again stays hidden with it");

  [view setRep:icon hiddenForFlight:NO];
  PASS(shownLabel(view) != nil, "the label comes back with its icon");

  [view release];
  [fm removeFileAtPath:dir handler:nil];
  [arp release];
  return 0;
}
