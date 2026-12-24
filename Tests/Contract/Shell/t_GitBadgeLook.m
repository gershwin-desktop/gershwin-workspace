/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_GitBadgeLook.m - how the Git badges of a working tree's folder look,
 * judged by the pixels on the screen: a pure red pill inside the top
 * right corner of a 48 point icon, 16 high, and none on the 16 point icons
 * of the list view (S-EXT-026); a disc that shades the folder over the
 * middle of its body, and no picture of a color of its own (S-EXT-029). */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

static int screenHeight;

/* The pixels of the screen inside rect (screen coordinates, y up), as
 * rows of "r g b" triples from the top left. */
typedef struct {
  int width, height;
  unsigned char *rgb;
} Shot;

static Shot Grab(NSRect rect)
{
  Shot s = { (int)NSWidth(rect), (int)NSHeight(rect), NULL };
  NSString *out = ShSh(
      [NSString stringWithFormat:@"DISPLAY=%@ import -window root -depth 8 png:- | "
                                 @"convert png:- -crop %dx%d+%d+%d +repage -depth 8 txt:-",
                                 ShDisplay(), s.width, s.height, (int)NSMinX(rect),
                                 screenHeight - (int)NSMaxY(rect)],
      NULL);

  s.rgb = calloc((size_t)(s.width * s.height * 3), 1);
  for (NSString *line in [out componentsSeparatedByString:@"\n"]) {
    int x, y, r, g, b;

    if (sscanf([line UTF8String], "%d,%d: (%d,%d,%d", &x, &y, &r, &g, &b) != 5 || x >= s.width ||
        y >= s.height) {
      continue;
    }
    s.rgb[(y * s.width + x) * 3] = (unsigned char)r;
    s.rgb[(y * s.width + x) * 3 + 1] = (unsigned char)g;
    s.rgb[(y * s.width + x) * 3 + 2] = (unsigned char)b;
  }
  return s;
}

static const unsigned char *At(Shot s, int x, int y)
{
  return s.rgb + (y * s.width + x) * 3;
}

static BOOL IsRed(const unsigned char *p)
{
  return p[0] > 150 && p[0] > p[1] + 60 && p[0] > p[2] + 60;
}

/* The rows and columns with any red, from the shot's top left;
 * NSZeroRect for none. */
static NSRect RedBounds(Shot s)
{
  int left = -1, right = -1, top = -1, bottom = -1;

  for (int y = 0; y < s.height; y++) {
    for (int x = 0; x < s.width; x++) {
      if (IsRed(At(s, x, y))) {
        left = left < 0 || x < left ? x : left;
        right = MAX(right, x);
        top = top < 0 ? y : top;
        bottom = y;
      }
    }
  }
  return left < 0 ? NSZeroRect : NSMakeRect(left, top, right - left + 1, bottom - top + 1);
}

static BOOL Near(CGFloat got, CGFloat want)
{
  return fabs(got - want) <= 1;
}

static NSRect IconFrame(WTPClient *c, NSNumber *window, NSString *name)
{
  return NSRectFromString([ShItemNamed(c, window, name) objectForKey:WTPItemIconFrame]);
}

/* The icon and a margin of 8 around it, where a badge may reach. */
static NSRect Around(NSRect icon)
{
  return NSInsetRect(icon, -8, -8);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Git badges on a working tree's icon")
  client = [WTPClient connectWithTimeout:30.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  NSString *geometry = [ShX(@"getdisplaygeometry")
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([geometry length] == 0) {
    SKIP("xdotool cannot reach the display of the application")
  }
  int status = -1;
  ShSh(@"command -v git >/dev/null", &status);
  if (status != 0) {
    SKIP("git is not installed")
  }
  screenHeight = [[[geometry componentsSeparatedByString:@" "] lastObject] intValue];
  [client waitUntilIdle:20.0];
  ShCloseViewersUnder(client, @"/");

  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"wtp-gitlook-%d", (int)getpid()]]
      stringByResolvingSymlinksInPath];
  NSString *repo = [root stringByAppendingPathComponent:@"repo"];
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm createDirectoryAtPath:[root stringByAppendingPathComponent:@"plain"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  [fm createDirectoryAtPath:repo withIntermediateDirectories:YES attributes:nil error:NULL];
  /* Seven new files: seven changes in either application's count. */
  ShSh([NSString stringWithFormat:@"cd '%@' && git init -q . && for i in 1 2 3 4 5 6 7; do "
                                  @"echo $i > u$i.txt; done",
                                  repo],
       NULL);

  NSNumber *w = [ShPlain([client.app openFolder:root newBrowser:NO]) objectForKey:WTPKeyWindow];
  [client waitUntilIdle:20.0];
  [client.app setFrame:@"{{60, 60}, {600, 400}}" ofWindow:w];
  [client.app setViewType:WTPViewTypeIcon ofWindow:w];
  [client waitUntilIdle:10.0];

  /* The count comes once git has answered, off the main thread. */
  NSRect icon = NSZeroRect, red = NSZeroRect;
  Shot shot = { 0, 0, NULL };
  for (int i = 0; i < 40 && NSIsEmptyRect(red); i++) {
    [NSThread sleepForTimeInterval:0.5];
    icon = IconFrame(client, w, @"repo");
    free(shot.rgb);
    shot = Grab(Around(icon));
    red = RedBounds(shot);
  }
  NSLog(@"icon %@, red %@", NSStringFromRect(icon), NSStringFromRect(red));
  if (NSWidth(icon) != 48) {
    SKIP("the folder's icons are not 48 points here")
  }
  /* In the shot the icon starts at 8, 8. */
  PASS(!NSIsEmptyRect(red), "S-EXT-026 the working tree's icon wears a count")
  PASS(Near(NSMinY(red), 8 + 2) && Near(NSHeight(red), 16),
       "S-EXT-026 the pill is 16 high, 2 below the icon's top (%s)",
       [NSStringFromRect(red) UTF8String])
  PASS(Near(NSMaxX(red), 8 + 48 - 2) && Near(NSWidth(red), 18),
       "S-EXT-026 it ends 2 inside the icon's right edge, 18 wide for one digit (%s)",
       [NSStringFromRect(red) UTF8String])
  const unsigned char *p = NSIsEmptyRect(red)
                               ? At(shot, 0, 0)
                               : At(shot, (int)NSMinX(red) + 3, (int)NSMidY(red));
  PASS(p[0] > 245 && p[1] < 10 && p[2] < 10, "S-EXT-026 the pill is pure red (%d %d %d)", p[0],
       p[1], p[2])

  /* The emblem shades the folder by a seventh to a sixth around the
   * branch: three points of the disc, as fractions of the icon from its
   * top left, against the same points of a plain folder's icon. */
  Shot plain = Grab(Around(IconFrame(client, w, @"plain")));
  static const int Points[3][2] = { { 19, 29 }, { 27, 35 }, { 31, 23 } };
  for (int i = 0; i < 3; i++) {
    const unsigned char *a = At(shot, 8 + Points[i][0], 8 + Points[i][1]);
    const unsigned char *b = At(plain, 8 + Points[i][0], 8 + Points[i][1]);
    double ratio = (a[0] + a[1] + a[2]) / (double)MAX(1, b[0] + b[1] + b[2]);
    PASS(ratio > 0.75 && ratio < 0.92,
         "S-EXT-029 the emblem shades the folder at %d,%d (%d %d %d over %d %d %d)",
         Points[i][0], Points[i][1], a[0], a[1], a[2], b[0], b[1], b[2])
  }
  free(plain.rgb);
  free(shot.rgb);

  /* The list view's small icons wear no count. */
  [client.app setViewType:WTPViewTypeList ofWindow:w];
  [client waitUntilIdle:10.0];
  [NSThread sleepForTimeInterval:1.5];
  NSRect row = NSRectFromString([ShItemNamed(client, w, @"repo") objectForKey:WTPItemFrame]);
  NSRect start = NSMakeRect(NSMinX(row), NSMinY(row), 60, NSHeight(row));
  shot = Grab(start);
  PASS(NSIsEmptyRect(RedBounds(shot)), "S-EXT-026 a list row's icon wears no count (%s)",
       [NSStringFromRect(RedBounds(shot)) UTF8String])
  free(shot.rgb);

  [client.app closeWindow:w];
  [client waitUntilIdle:10.0];
  [fm removeItemAtPath:root error:NULL];
  END_SET("Git badges on a working tree's icon")
  [pool release];
  return 0;
}
