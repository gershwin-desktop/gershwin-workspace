/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Dock+Insertion.m - icons growing into the Dock and shrinking out of it. */

#include "config.h"
#import <AppKit/AppKit.h>
#import "DockPrivate.h"
#import "DockInsertion.h"

@implementation Dock (Insertion)

/* An item added while the Dock is on the screen grows in; one added while
 * it is built, or into a gap a drag has already opened, is simply there. */
- (void)growIn:(NSView *)item
{
  if ([[self window] isVisible] == NO
      || targetIndex != -1 || folderTargetIndex != -1
      || [[NSUserDefaults standardUserDefaults] boolForKey: @"GSReduceMotion"])
    return;

  if (insertions == nil)
    insertions = [NSMutableDictionary new];
  [insertions setObject: [NSNumber numberWithDouble:
                                     [NSDate timeIntervalSinceReferenceDate]]
                 forKey: [NSValue valueWithNonretainedObject: item]];
  if (insertionTimer == nil)
    insertionTimer = [NSTimer scheduledTimerWithTimeInterval: 1.0 / 60.0
                                                      target: self
                                                    selector: @selector(insertionTick:)
                                                    userInfo: nil
                                                     repeats: YES];
}

/* insertions does not retain its items, and even looking a key up messages
 * the item (NSValue's -isEqual:), so an item must leave it while it is still
 * alive.  Every way out of the Dock - -removeIcon:, a vanished miniature,
 * -replaceSubview:with: - ends here, so none of them can leave a dangling
 * entry for the next tick; that tick also lays out and stops by itself once
 * nothing is left. */
- (void)willRemoveSubview:(NSView *)subview
{
  [insertions removeObjectForKey: [NSValue valueWithNonretainedObject: subview]];
  [super willRemoveSubview: subview];
}

- (CGFloat)presenceOf:(NSView *)item
{
  NSNumber *added = [insertions objectForKey:
                                  [NSValue valueWithNonretainedObject: item]];

  if (added == nil)
    return 1.0;
  return DockInsertionPresence([NSDate timeIntervalSinceReferenceDate]
                                 - [added doubleValue],
                               DOCK_INSERTION_DURATION);
}

/* The length the growing items do not take yet. */
- (CGFloat)missingLength
{
  NSEnumerator *e = [insertions keyEnumerator];
  NSValue *key;
  CGFloat missing = 0;

  while ((key = [e nextObject]) != nil)
    missing += baseCell * (1.0 - [self presenceOf: [key nonretainedObjectValue]]);
  return missing;
}

- (void)insertionTick:(NSTimer *)timer
{
  NSEnumerator *e = [[insertions allKeys] objectEnumerator];
  NSValue *key;

  /* Items taken out again meanwhile are already gone (-willRemoveSubview:). */
  while ((key = [e nextObject]) != nil)
    {
      if ([self presenceOf: [key nonretainedObjectValue]] >= 1.0)
        [insertions removeObjectForKey: key];
    }

  [self layoutIcons];

  if ([insertions count] == 0)
    {
      [insertionTimer invalidate];
      insertionTimer = nil;
      /* Applications' windows minimize into where their icons ended up. */
      [self updateIconGeometries];
    }
}

@end
