/* t_FSNIconToolTip.m - an icon's tip describes the well-known folder it
 * shows, and an icon moved on to another item does not keep the tip of the
 * one before.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <AppKit/AppKit.h>

#import "FSNFunctions.h"
#import "FSNIcon.h"
#import "FSNode.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *plain;
  FSNIcon *icon;
  NSWindow *window;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  plain = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_FSNIconToolTip_%d", (int)getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:plain
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];

  icon = [[FSNIcon alloc] initForNode:[FSNode nodeWithPath:@"/etc"]
                         nodeInfoType:FSNInfoNameType
                         extendedType:nil
                             iconSize:48
                         iconPosition:NSImageAbove
                            labelFont:[NSFont systemFontOfSize:12]
                            textColor:[NSColor blackColor]
                            gridIndex:0
                            dndSource:NO
                            acceptDnd:NO
                            slideBack:NO];
  PASS_EQUAL([icon toolTip], GSDirectoryDescriptionForPath(@"/etc"),
             "a well-known folder's icon describes it");

  window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 200)
                                       styleMask:NSBorderlessWindowMask
                                         backing:NSBackingStoreBuffered
                                           defer:YES];
  [[window contentView] addSubview:icon];
  PASS_EQUAL([icon toolTip], GSDirectoryDescriptionForPath(@"/etc"),
             "it keeps the description in a window");

  [icon setNode:[FSNode nodeWithPath:plain]];
  PASS([icon toolTip] == nil, "moved on to a plain folder, it has no tip");

  [icon release];
  [window release];
  [[NSFileManager defaultManager] removeItemAtPath:plain error:NULL];
  [arp release];
  return 0;
}
