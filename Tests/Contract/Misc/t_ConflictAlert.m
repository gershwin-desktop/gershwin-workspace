/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ConflictAlert.m - the name conflict question and its Apply to All checkbox (S-OPS-101),
 * seen from the X side because a modal panel does not answer the test protocol: two items
 * copied onto two of the same names are asked about one at a time while Apply to All is
 * unchecked, as it is at first; checked from the keyboard (Tab from the default button, then
 * Space), the answer to the first is the answer to both and no second question comes. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "../Shell/ShellHelpers.h"

/* Whether the X window wid is the question: a nameless window of the application at least 500
 * wide, but narrower than the screen as the desktop is not. */
static BOOL IsQuestion(NSString *wid)
{
  int screenWidth = 0, screenHeight = 0;
  NSString *name, *geometry;
  int w = 0, h = 0;

  if ([wid length] == 0
      || ![[ShX([NSString stringWithFormat: @"getwindowpid %@", wid])
              stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]]
            isEqual: ShAppPid()])
    {
      return NO;
    }
  name = [ShX([NSString stringWithFormat: @"getwindowname %@", wid])
             stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([name length] > 0)
    {
      return NO;
    }
  sscanf([ShX(@"getdisplaygeometry") UTF8String], "%d %d", &screenWidth, &screenHeight);
  geometry = ShX([NSString stringWithFormat: @"getwindowgeometry %@", wid]);
  return sscanf([[geometry stringByReplacingOccurrencesOfString: @"\n" withString: @" "] UTF8String],
                "%*[^G]Geometry: %dx%d", &w, &h) == 2 && w >= 500 && w < screenWidth && h > 50;
}

/* The X id of the question when it is up, else nil. */
static NSString *QuestionWindow(void)
{
  NSArray *ids = [ShX([NSString stringWithFormat: @"search --onlyvisible --pid %@", ShAppPid()])
                     componentsSeparatedByString: @"\n"];
  NSUInteger i;

  for (i = 0; i < [ids count]; i++)
    {
      if (IsQuestion([ids objectAtIndex: i]))
        {
          return [ids objectAtIndex: i];
        }
    }
  return nil;
}

static BOOL QuestionShown(void)
{
  return QuestionWindow() != nil;
}

/* Whether the question is up and has the keyboard.  Each question is a new window, and the
 * keyboard comes to it a moment after it is mapped, on a busy machine well after: a key
 * pressed before that goes to the window that had the keyboard, which the modal question
 * keeps from acting on it, and the question stays up.  The window manager gives the keyboard
 * to the question inside its frame, which the search finds: the window with the keyboard is
 * looked at itself, and has to be mapped, as the question that went before is not. */
static BOOL QuestionHasKeys(void)
{
  NSString *wid = [ShX(@"getwindowfocus")
                     stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  NSString *state = ShSh([NSString stringWithFormat: @"DISPLAY=%@ xwininfo -id %@", ShDisplay(),
                                   wid], NULL);

  return [state rangeOfString: @"IsViewable"].location != NSNotFound && IsQuestion(wid);
}

/* Waits until the question is up (shown YES) or gone (shown NO); with keys, until it is up
 * and has the keyboard too. */
static BOOL WaitForQuestionKeys(BOOL shown, BOOL keys, NSTimeInterval limit)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: limit];

  do
    {
      /* Every look runs xdotool a few times: without a pool of its own a long wait runs out
       * of file descriptors. */
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      BOOL seen = (keys ? QuestionHasKeys() : (QuestionShown() == shown));

      [pool release];
      if (seen)
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([end timeIntervalSinceNow] > 0);
  return NO;
}

static BOOL WaitForQuestion(BOOL shown, NSTimeInterval limit)
{
  return WaitForQuestionKeys(shown, NO, limit);
}

/* Presses a key in the question once it has the keyboard. */
static BOOL KeyInQuestion(NSString *key)
{
  BOOL keys = WaitForQuestionKeys(YES, YES, 10.0);

  ShX([@"key " stringByAppendingString: key]);
  return keys;
}

/* Answers every question still up with Stop.  The question is modal: one left up keeps the
 * application from answering the test protocol, and every later test of the suite, which
 * shares the application, would fail on it. */
static void StopQuestions(void)
{
  int i;

  for (i = 0; i < 5 && WaitForQuestion(YES, 1.0); i++)
    {
      KeyInQuestion(@"Escape");
      WaitForQuestion(NO, 6.0);
    }
}

static NSString *Read(NSString *path)
{
  return [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: NULL];
}

static NSUInteger Count(NSString *dir)
{
  return [[[NSFileManager defaultManager] contentsOfDirectoryAtPath: dir error: NULL] count];
}

static BOOL WaitForCount(NSString *dir, NSUInteger count, NSTimeInterval limit)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: limit];

  do
    {
      if (Count(dir) == count)
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([end timeIntervalSinceNow] > 0);
  return NO;
}

/* Copies a.txt and b.txt of src onto the a.txt and b.txt that dst holds, by an Option drag. */
static void CopyOnto(WTPClient *client, NSDictionary *win, NSString *src, NSString *dst)
{
  [[NSFileManager defaultManager] removeItemAtPath: dst error: NULL];
  ShWrite([dst stringByAppendingPathComponent: @"a.txt"], @"old a");
  ShWrite([dst stringByAppendingPathComponent: @"b.txt"], @"old b");
  NS_DURING
    [client.app dragItems: [NSArray arrayWithObjects: @"a.txt", @"b.txt", nil]
                 inWindow: [win objectForKey: WTPWindowNumber]
                   toPath: dst
                modifiers: @"alt"];
  NS_HANDLER
    /* The question is modal: the answer to the call may not come. */
  NS_ENDHANDLER
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Misc: the conflict question")
    NSString *root, *src, *dst;
    NSDictionary *win;
    BOOL asked;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"conflictalert");
    src = [root stringByAppendingPathComponent: @"src"];
    dst = [root stringByAppendingPathComponent: @"dst"];
    ShWrite([src stringByAppendingPathComponent: @"a.txt"], @"new a");
    ShWrite([src stringByAppendingPathComponent: @"b.txt"], @"new b");
    [client.app openFolder: src newBrowser: YES];
    [client waitUntilIdle: 10.0];
    win = ShViewerFor(client, src, 5.0);
    ShSetReplyTimeout(client, 4.0);

    /* Apply to All unchecked: Keep Both answers a.txt only, and b.txt is asked about. */
    CopyOnto(client, win, src, dst);
    asked = WaitForQuestion(YES, 6.0);
    PASS(asked, "S-OPS-101 copying onto a taken name asks")
    if (!asked)
      {
        StopQuestions();
        [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
        SKIP("no conflict question came")
      }
    KeyInQuestion(@"Return");
    /* The answer for a.txt is given once its copy is there.  The question for b.txt comes
     * only after that, on a busy machine well over a second later, and a look can miss a
     * mapped window for a moment: it is waited for, not looked at once.  Had the answer
     * gone to b.txt too, a fourth item would be there. */
    asked = WaitForCount(dst, 3, 6.0) && WaitForQuestion(YES, 10.0);
    PASS(asked && Count(dst) == 3,
         "S-OPS-101 with Apply to All unchecked the next item is asked about")
    PASS(KeyInQuestion(@"Escape") && WaitForQuestion(NO, 6.0), "Escape stops the copy")
    [NSThread sleepForTimeInterval: 1.0];
    PASS(Count(dst) == 3 && [Read([dst stringByAppendingPathComponent: @"a.txt"]) isEqual: @"old a"]
         && [Read([dst stringByAppendingPathComponent: @"b.txt"]) isEqual: @"old b"],
         "Keep Both kept a.txt and added a copy, Stop left b.txt alone (%lu items)",
         (unsigned long)Count(dst))

    /* Apply to All checked from the keyboard: Keep Both answers both.  A question the first
     * copy left up would take these keys. */
    StopQuestions();
    [client waitUntilIdle: 10.0];
    CopyOnto(client, win, src, dst);
    PASS(WaitForQuestion(YES, 6.0), "the second copy asks again")
    KeyInQuestion(@"Tab");
    [NSThread sleepForTimeInterval: 0.3];
    ShX(@"key space");
    [NSThread sleepForTimeInterval: 0.3];
    ShX(@"key Return");
    /* Answered for both, b.txt gets its copy too and nobody is asked; a look for no question
     * alone would pass before a late question came.  The old application's checkbox takes
     * no keyboard focus: Tab skips it, and b.txt is asked about. */
    asked = !WaitForCount(dst, 4, 6.0);
    WTP_PASS_FIXED(!asked && !QuestionShown(), "S-OPS-101",
                   "Apply to All, checked with Tab and Space, answers the other items too");
    if (asked && WaitForQuestion(YES, 10.0))
      {
        KeyInQuestion(@"Escape");
        WaitForQuestion(NO, 6.0);
      }
    [NSThread sleepForTimeInterval: 1.0];
    WTP_PASS_FIXED(Count(dst) == 4
                   && [Read([dst stringByAppendingPathComponent: @"a.txt"]) isEqual: @"old a"]
                   && [Read([dst stringByAppendingPathComponent: @"b.txt"]) isEqual: @"old b"],
                   "S-OPS-101", "both were kept with a copy beside them (%lu items)",
                   (unsigned long)Count(dst));
    StopQuestions();
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("Misc: the conflict question")

  [pool release];
  return 0;
}
