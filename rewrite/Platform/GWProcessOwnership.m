/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWProcessOwnership.h"
#include <errno.h>
#include <signal.h>
#include <unistd.h>

NSString *const GWLaunchNoticeDisplayKey = @"GWLaunchDisplay";

/* Splits "host:N.S" at the last colon.  Returns NO for a name without a
 * number.  A missing screen is 0. */
static BOOL SplitDisplay(NSString *name, NSString **host, NSInteger *server, NSInteger *screen)
{
  NSRange colon = [name rangeOfString:@":" options:NSBackwardsSearch];
  if ([name length] == 0 || colon.location == NSNotFound) {
    return NO;
  }
  NSString *rest = [name substringFromIndex:colon.location + 1];
  NSArray *parts = [rest componentsSeparatedByString:@"."];
  NSCharacterSet *notDigits = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
  NSString *serverText = [parts objectAtIndex:0];
  NSString *screenText = [parts count] > 1 ? [parts objectAtIndex:1] : @"0";
  if ([parts count] > 2 || [serverText length] == 0 || [screenText length] == 0 ||
      [serverText rangeOfCharacterFromSet:notDigits].location != NSNotFound ||
      [screenText rangeOfCharacterFromSet:notDigits].location != NSNotFound) {
    return NO;
  }
  *host = [[name substringToIndex:colon.location] lowercaseString];
  *server = [serverText integerValue];
  *screen = [screenText integerValue];
  return YES;
}

BOOL GWDisplayNameIsLocal(NSString *name)
{
  NSString *host = nil;
  NSInteger server = 0;
  NSInteger screen = 0;
  return SplitDisplay(name, &host, &server, &screen) &&
         ([host length] == 0 || [host isEqualToString:@"unix"]);
}

BOOL GWSameDisplay(NSString *a, NSString *b)
{
  NSString *hostA = nil;
  NSString *hostB = nil;
  NSInteger serverA = 0, serverB = 0, screenA = 0, screenB = 0;
  if (!SplitDisplay(a, &hostA, &serverA, &screenA) ||
      !SplitDisplay(b, &hostB, &serverB, &screenB)) {
    return NO;
  }
  if (serverA != serverB || screenA != screenB) {
    return NO;
  }
  BOOL localA = GWDisplayNameIsLocal(a);
  BOOL localB = GWDisplayNameIsLocal(b);
  if (localA || localB) {
    return localA && localB;
  }
  return [hostA isEqualToString:hostB];
}

BOOL GWLaunchNoticeIsOurs(int pid, NSString *noticeDisplay, int processUser,
                          NSString *processDisplay, int ourUser, NSString *ourDisplay)
{
  BOOL hasNoticeDisplay = [noticeDisplay length] > 0;
  if (pid <= 0 && !hasNoticeDisplay) {
    return NO;
  }
  if (pid > 0 && (processUser == GWUserOther || (processUser >= 0 && processUser != ourUser))) {
    return NO;
  }
  /* What the notice says of its display is better than what the program's
   * environment says, which a program may have rewritten. */
  NSString *display = hasNoticeDisplay ? noticeDisplay : processDisplay;
  if ([display length] > 0 && [ourDisplay length] > 0) {
    return GWSameDisplay(display, ourDisplay);
  }
  return YES;
}

int GWUserOfProcess(int pid)
{
  if (pid <= 0) {
    return -1;
  }
  NSString *folder = [NSString stringWithFormat:@"/proc/%d", pid];
  NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:folder
                                                                              error:NULL];
  if (attributes != nil) {
    return [[attributes objectForKey:NSFileOwnerAccountID] intValue];
  }
  /* No /proc (the BSDs): another user's process refuses a null signal. */
  if (kill(pid, 0) == -1 && errno == EPERM && geteuid() != 0) {
    return GWUserOther;
  }
  return -1;
}

NSString *GWDisplayOfProcess(int pid)
{
  if (pid <= 0) {
    return nil;
  }
  NSData *environment =
      [NSData dataWithContentsOfFile:[NSString stringWithFormat:@"/proc/%d/environ", pid]];
  const char *bytes = [environment bytes];
  NSUInteger length = [environment length];
  NSUInteger start = 0;
  for (NSUInteger i = 0; i <= length; i++) {
    if (i == length || bytes[i] == '\0') {
      if (i - start > 8 && memcmp(bytes + start, "DISPLAY=", 8) == 0) {
        return [[NSString alloc] initWithBytes:bytes + start + 8
                                        length:i - start - 8
                                      encoding:NSUTF8StringEncoding];
      }
      start = i + 1;
    }
  }
  return nil;
}

BOOL GWLaunchNoticeBelongsToSession(NSDictionary *info)
{
  int pid = [[info objectForKey:@"NSApplicationProcessIdentifier"] intValue];
  NSString *noticeDisplay = [info objectForKey:GWLaunchNoticeDisplayKey];
  if (![noticeDisplay isKindOfClass:[NSString class]]) {
    noticeDisplay = nil;
  }
  const char *ours = getenv("DISPLAY");
  NSString *ourDisplay = ours != NULL ? [NSString stringWithUTF8String:ours] : nil;
  return GWLaunchNoticeIsOurs(pid, noticeDisplay, GWUserOfProcess(pid), GWDisplayOfProcess(pid),
                              (int)getuid(), ourDisplay);
}
