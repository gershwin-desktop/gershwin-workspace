/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

#import "GWModifierState.h"
#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSDisplayServer.h>

NSArray *GWOptionKeysymNames(NSUserDefaults *defaults)
{
  NSString *first = [defaults stringForKey: @"GSFirstAlternateKey"];
  NSString *second = [defaults stringForKey: @"GSSecondAlternateKey"];
  NSMutableArray *names = [NSMutableArray array];

  /* libs-back's own default when the user set nothing. */
  [names addObject: (first != nil) ? first : @"Alt_R"];
  if (second != nil && [second isEqual: [names objectAtIndex: 0]] == NO)
    {
      [names addObject: second];
    }
  return names;
}

#ifdef _WIN32
#include <windows.h>

BOOL GWOptionKeyIsDown(void)
{
  return ((GetAsyncKeyState(VK_MENU) & 0x8000) != 0);
}

#else
#include <X11/Xlib.h>
#include <X11/keysym.h>

/* Whether any key that produces sym in any column is down in keymap. A keysym
 * can sit on several keycodes (Super_L twice on common layouts). */
static BOOL keysymIsDown(Display *dpy, KeySym sym, const char keymap[32])
{
  int minCode, maxCode, perCode, code, col;
  KeySym *map;
  BOOL down = NO;

  XDisplayKeycodes(dpy, &minCode, &maxCode);
  map = XGetKeyboardMapping(dpy, minCode, maxCode - minCode + 1, &perCode);
  if (map == NULL)
    {
      return NO;
    }
  for (code = minCode; code <= maxCode && down == NO; code++)
    {
      for (col = 0; col < perCode; col++)
        {
          if (map[(code - minCode) * perCode + col] == sym)
            {
              if (keymap[code / 8] & (1 << (code % 8)))
                {
                  down = YES;
                }
              break;
            }
        }
    }
  XFree(map);
  return down;
}

BOOL GWOptionKeyIsDown(void)
{
  Display *dpy = (Display *)[GSCurrentServer() serverDevice];
  NSArray *names = GWOptionKeysymNames([NSUserDefaults standardUserDefaults]);
  char keymap[32];
  NSUInteger i;

  if (dpy == NULL)
    {
      return NO;
    }
  XQueryKeymap(dpy, keymap);
  for (i = 0; i < [names count]; i++)
    {
      KeySym sym = XStringToKeysym([[names objectAtIndex: i] UTF8String]);

      /* libs-back falls back to Mode_switch when the first Option keysym is
       * on no key, so the same key counts as Option here. */
      if (i == 0 && (sym == NoSymbol || XKeysymToKeycode(dpy, sym) == 0))
        {
          sym = XK_Mode_switch;
        }
      if (sym != NoSymbol && keysymIsDown(dpy, sym, keymap))
        {
          return YES;
        }
    }
  return NO;
}
#endif /* !_WIN32 */
