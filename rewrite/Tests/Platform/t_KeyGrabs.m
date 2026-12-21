/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Global key grabs against a private Xvfb (S-PLAT-404 to S-PLAT-406).  The
 * keys are pressed with xdotool, which uses the XTest extension, so the
 * server itself decides who gets a grabbed key; the test skips the press
 * checks where xdotool is missing. */

#import "GWWindowServer.h"
#import "PlatformTestSupport.h"
#import "Testing.h"

#include <stdlib.h>

static NSMutableArray *Seen;

/* Presses keys on the private server and runs the loop until the handler
 * has been called count times or a second has passed. */
static void Press(NSString *display, NSString *keys, NSUInteger count)
{
  NSString *command =
      [NSString stringWithFormat:@"DISPLAY=%@ xdotool %@ >/dev/null 2>&1", display, keys];
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:3.0];
  NSTask *task = [[[NSTask alloc] init] autorelease];

  /* The loop keeps running while xdotool does: the handler must see the
   * keyboard as it is while the keys are held. */
  [task setLaunchPath:@"/bin/sh"];
  [task setArguments:@[ @"-c", command ]];
  [task launch];
  while (([task isRunning] || [Seen count] < count) && [end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    if (![task isRunning] && [Seen count] >= count) {
      break;
    }
    if (![task isRunning] && [end timeIntervalSinceNow] < 2.0) {
      break;
    }
  }
}

int main(void)
{
  @autoreleasepool {
    NSString *display = StartPrivateServer();
    if (display == nil) {
      PASS(NO, "a private X server starts");
      return 0;
    }
    Seen = [[NSMutableArray alloc] init];
    GWWindowServer *grabber = [[GWWindowServer alloc] initWithDisplayName:display];
    GWWindowServer *rival = [[GWWindowServer alloc] initWithDisplayName:display];
    BOOL haveXdotool = system("command -v xdotool >/dev/null 2>&1") == 0;

    START_SET("S-PLAT-404 grabs")
    PASS([grabber keyGrabsAvailable], "a connection of its own can grab");
    PASS(![grabber grabKey:@"nosuchkeyname" modifiers:GWKeyModifierCommand],
         "an unknown key cannot be grabbed");
    [grabber setKeyHandler:^(NSString *key, GWKeyModifiers modifiers) {
      [Seen addObject:[NSString stringWithFormat:@"%@/%lu", key, (unsigned long)modifiers]];
    }];
    PASS([grabber grabKey:@"space" modifiers:GWKeyModifierCommand], "Alt+Space is grabbed");
    PASS([grabber grabKey:@"w" modifiers:GWKeyModifierCommand | GWKeyModifierShift],
         "Alt+Shift+W is grabbed");
    PASS([grabber grabKey:@"e" modifiers:GWKeyModifierOption], "Option+E is grabbed");
    PASS([grabber grabKey:@"page_up" modifiers:GWKeyModifierControl],
         "a key named as the pane writes it (Page_Up) is found");
    PASS([grabber grabKey:@"xf86audioraisevolume" modifiers:0],
         "a multimedia key is grabbed without a modifier");
    PASS(![grabber grabKey:@"a" modifiers:GWKeyModifierMod2],
         "the Num Lock modifier cannot be part of a shortcut");
    END_SET("S-PLAT-404 grabs")

    START_SET("S-PLAT-405 another client holds the key")
    PASS(![rival grabKey:@"space" modifiers:GWKeyModifierCommand],
         "a second client cannot grab the same combination");
    PASS([rival grabKey:@"space" modifiers:GWKeyModifierControl], "another combination is free");
    [rival releaseKeyGrabs];
    END_SET("S-PLAT-405 another client holds the key")

    if (haveXdotool) {
      START_SET("S-PLAT-406 key presses")
      Press(display, @"key alt+space", 1);
      PASS([Seen count] == 1 && [[Seen objectAtIndex:0] isEqualToString:@"space/4"],
           "Alt+Space reaches the handler as space with the Command modifier (%s)",
           [[Seen description] UTF8String]);
      Press(display, @"key Caps_Lock alt+space Caps_Lock", 2);
      PASS([Seen count] == 2 && [[Seen objectAtIndex:1] isEqualToString:@"space/4"],
           "Caps Lock does not change which shortcut a key is (%s)",
           [[Seen description] UTF8String]);
      Press(display, @"key Num_Lock alt+space Num_Lock", 3);
      PASS([Seen count] == 3, "Num Lock does not either (%s)", [[Seen description] UTF8String]);
      Press(display, @"key alt+shift+w", 4);
      PASS([Seen count] == 4 && [[Seen objectAtIndex:3] isEqualToString:@"w/5"],
           "Shift keeps the key name (%s)", [[Seen description] UTF8String]);
      Press(display, @"keydown Alt_R sleep 0.3 key e sleep 0.3 keyup Alt_R", 5);
      PASS([Seen count] == 5 && [[Seen objectAtIndex:4] isEqualToString:@"e/16"],
           "the right Alt key is Option, apart from the Command key (%s)",
           [[Seen description] UTF8String]);
      Press(display, @"key XF86AudioRaiseVolume", 6);
      PASS([Seen count] == 6 && [[Seen objectAtIndex:5] isEqualToString:@"xf86audioraisevolume/0"],
           "a multimedia key arrives under its X name (%s)", [[Seen description] UTF8String]);
      [grabber releaseKeyGrabs];
      Press(display, @"key alt+space", 7);
      PASS([Seen count] == 6, "a released grab no longer delivers");
      PASS([rival grabKey:@"space" modifiers:GWKeyModifierCommand],
           "and the combination is free for others");
      END_SET("S-PLAT-406 key presses")
    }

    [grabber close];
    [rival close];
    [grabber release];
    [rival release];
    StopPrivateServer();
  }
  return 0;
}
