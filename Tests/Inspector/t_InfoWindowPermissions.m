/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

/* t_InfoWindowPermissions - the octal mode field, the execute and special
 * check boxes and the Unix rows of an Info window follow the file and
 * change it.  Needs a display (a private one, never a live desktop). */

#import "InfoWindow.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#include <sys/stat.h>

#ifdef _WIN32
/* No lstat facts, octal mode or special bits on Windows. */
int main(void)
{
  return 0;
}
#else

static unsigned long modeOf(NSString *path)
{
  struct stat st;

  stat([path fileSystemRepresentation], &st);
  return st.st_mode & 07777;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *file = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwinfoperm-%d.sh",
                                                                (int)getpid()]];
  InfoWindow *info;
  NSTextField *mode;
  NSView *unixBody;
  NSArray *disclosures;
  NSArray *exec;
  NSArray *special;
  NSArray *rows;
  NSDictionary *row;
  NSUInteger i;
  BOOL inodeShown = NO;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  /* A fresh user: nothing remembered about which sections are open. */
  [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"InfoWindowOpenSections"];
  [@"#!/bin/sh\n" writeToFile:file atomically:NO];
  chmod([file fileSystemRepresentation], 0644);

  info = [[InfoWindow alloc] initWithPath:file labelWriter:nil];
  [info refresh];
  unixBody = [info valueForKey:@"_unixBody"];
  PASS(unixBody != nil && [unixBody isHidden], "the Unix section starts collapsed");
  disclosures = [info valueForKey:@"_disclosures"];
  for (i = 0; i < [disclosures count]; i++) {
    NSButton *b = [disclosures objectAtIndex:i];

    if ([[b title] isEqual:@"Unix"]) {
      [b setState:NSOnState];
      [info toggleSection:b];
    }
  }
  PASS([unixBody isHidden] == NO, "clicking its title opens it");
  mode = [info valueForKey:@"_modeField"];
  PASS([mode isDescendantOf:unixBody], "the mode field is in the Unix section");
  PASS([[[info valueForKey:@"_executeBoxes"] objectAtIndex:0] isDescendantOf:unixBody] &&
           [[[info valueForKey:@"_specialBoxes"] objectAtIndex:0] isDescendantOf:unixBody],
       "so are the execute and special boxes");
  exec = [info valueForKey:@"_executeBoxes"];
  special = [info valueForKey:@"_specialBoxes"];
  PASS([[mode stringValue] isEqual:@"644"], "the field shows the mode on disk");
  PASS([exec count] == 3 && [[exec objectAtIndex:0] state] == NSOffState,
       "execute is off for a plain file");

  [[exec objectAtIndex:0] setState:NSOnState];
  [info executeChanged:[exec objectAtIndex:0]];
  PASS(modeOf(file) == 0744 && [[mode stringValue] isEqual:@"744"],
       "the Execute box makes the script executable and the field follows");

  [mode setStringValue:@"4755"];
  [info modeChanged:mode];
  PASS(modeOf(file) == 04755, "typing 4755 sets setuid and the bits");
  PASS([[special objectAtIndex:0] state] == NSOnState &&
           [[special objectAtIndex:1] state] == NSOffState,
       "the setuid box follows the field");

  [[special objectAtIndex:0] setState:NSOffState];
  [info specialChanged:[special objectAtIndex:0]];
  PASS(modeOf(file) == 0755, "unchecking setuid clears the bit");

  rows = [info valueForKey:@"_unixRows"];
  for (i = 0; i < [rows count]; i++) {
    row = [rows objectAtIndex:i];
    if ([[row objectForKey:@"key"] isEqual:@"inode"]) {
      inodeShown = [[[row objectForKey:@"value"] stringValue] length] > 0 &&
                   [[row objectForKey:@"value"] isHidden] == NO;
    }
  }
  PASS(inodeShown, "the Unix section shows the inode");

  [info release];
  [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
  [arp release];
  return 0;
}
#endif
