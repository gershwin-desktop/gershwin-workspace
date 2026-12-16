/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Thumbnails.m - stored thumbnails and the cost of a burst of icon loads:
 * Q-A-0300 (format on disk, bounded decode), Q-B-0017 (a burst of finished
 * loads costs a bounded amount of work).  Q-B-0017 is a time and CPU upper
 * bound well above what the old application needs, not a redraw count: WTP
 * has no redraw counter. */

#import "Testing.h"
#import "WTPExpect.h"
#import "MiscSupport.h"

static WTPClient *client;

static void showPreview(void)
{
  NSDictionary *item = [client menuItem: @"View > Show Preview"];

  if ([[item objectForKey: WTPMenuState] intValue] != 1)
    {
      [client.app performMenuItem: @"View > Show Preview"];
      [client waitUntilIdle: 60.0];
    }
}

/* The tEXt chunks of a PNG ahead of the first IDAT, and whether any chunk
 * of type IDAT precedes a tEXt chunk. */
static BOOL parsePNG(NSData *d, NSMutableString *text, BOOL *textAfterData)
{
  const unsigned char *b = [d bytes];
  size_t o = 8, n = [d length];
  BOOL seenData = NO;

  if (n < 8 || memcmp(b, "\x89PNG\r\n\x1a\n", 8) != 0)
    {
      return NO;
    }
  *textAfterData = NO;
  while (o + 12 <= n)
    {
      uint32_t len = ((uint32_t)b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

      if (o + 12 + len > n)
        {
          return NO;
        }
      if (memcmp(b + o + 4, "IDAT", 4) == 0)
        {
          seenData = YES;
        }
      else if (memcmp(b + o + 4, "tEXt", 4) == 0)
        {
          NSString *s = [[[NSString alloc] initWithBytes: b + o + 8
                                                  length: len
                                                encoding: NSISOLatin1StringEncoding] autorelease];

          if (seenData)
            {
              *textAfterData = YES;
            }
          else if (s != nil)
            {
              [text appendString: s];
              [text appendString: @"\n"];
            }
        }
      o += 12 + len;
    }
  return YES;
}

static NSData *oversizedPNG(void)
{
  NSMutableData *png = [NSMutableData dataWithBytes: "\x89PNG\r\n\x1a\n" length: 8];
  NSMutableData *ihdr = [NSMutableData data];

  MSAppendBE32(ihdr, 60000);
  MSAppendBE32(ihdr, 60000);
  [ihdr appendBytes: "\x08\x06\x00\x00\x00" length: 5];
  MSAppendChunk(png, "IHDR", ihdr);
  MSAppendChunk(png, "IDAT", [NSData dataWithBytes: "\x78\x01\x01\x00\x00\xff\xff\x00\x00\x00\x01" length: 11]);
  MSAppendChunk(png, "IEND", [NSData data]);
  return png;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  client = [WTPClient connectWithTimeout: 3.0];

  START_SET("Q-A-0300 stored thumbnail format")
    NSString *root, *tag, *thumbs, *mine = nil;
    NSNumber *win = nil;
    NSMutableString *text = [NSMutableString string];
    BOOL after = NO, parsed = NO;
    NSArray *files;
    NSUInteger i;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"thumb");
    tag = [root lastPathComponent];
    [MSMakePNG(300, 200) writeToFile: [root stringByAppendingPathComponent: @"photo.png"] atomically: NO];
    [oversizedPNG() writeToFile: [root stringByAppendingPathComponent: @"huge.png"] atomically: NO];
    MSOpen(client, root, YES, &win);
    showPreview();
    thumbs = [NSHomeDirectory() stringByAppendingPathComponent: @"Library/Thumbnails"];
    for (i = 0; i < 100 && mine == nil; i++)
      {
        files = [fm contentsOfDirectoryAtPath: thumbs error: NULL];
        {
          NSUInteger k;

          for (k = 0; k < [files count]; k++)
            {
              NSString *f = [files objectAtIndex: k];
              NSData *d;
              NSMutableString *t = [NSMutableString string];
              BOOL a = NO;

              if (![f hasSuffix: @".png"])
                {
                  continue;
                }
              d = [NSData dataWithContentsOfFile: [thumbs stringByAppendingPathComponent: f]];
              if (parsePNG(d, t, &a) && [t rangeOfString: tag].location != NSNotFound)
                {
                  mine = f;
                  [text setString: t];
                  after = a;
                  parsed = YES;
                }
            }
        }
        if (mine == nil)
          {
            [NSThread sleepForTimeInterval: 0.1];
          }
      }
    PASS(mine != nil, "Q-A-0300 a thumbnail of the fixture picture was stored")
    PASS(parsed && [text rangeOfString: tag].location != NSNotFound,
         "Q-A-0300 the stored PNG names its source in text chunks ahead of the image data")
    PASS(parsed && !after, "Q-A-0300 no text chunk follows the image data")
    PASS([text rangeOfString: @"huge.png"].location == NSNotFound,
         "Q-A-0300 a picture too large to expand is not stored")
    PASS([client.app wtpVersion] == WTPProtocolVersion && [client waitUntilIdle: 30.0],
         "Q-A-0300 the application is alive and idle after the oversized picture")
    [client.app closeWindow: win];
    [client waitUntilIdle: 30.0];
  END_SET("Q-A-0300 stored thumbnail format")

  START_SET("Q-B-0017 burst of icon loads is bounded")
    NSString *root;
    NSNumber *win = nil;
    NSDate *start;
    NSTimeInterval spent;
    long t0, t1, ticks;
    int pid, k;
    BOOL idle;
    /* Measured on the old application: about 0.5 s and 35 ticks for 120
     * pictures; the bounds are several times that. */
    const NSTimeInterval timeBound = 15.0;
    const long tickBound = 500;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"burst");
    {
      NSData *png = MSMakePNG(160, 120);

      for (k = 0; k < 120; k++)
        {
          [png writeToFile: [root stringByAppendingPathComponent: [NSString stringWithFormat: @"p%03d.png", k]]
                atomically: NO];
        }
    }
    pid = MSAppPid();
    t0 = pid > 0 ? MSCpuTicks(pid) : -1;
    start = [NSDate date];
    MSOpen(client, root, YES, &win);
    showPreview();
    idle = [client waitUntilIdle: 60.0];
    spent = -[start timeIntervalSinceNow];
    t1 = pid > 0 ? MSCpuTicks(pid) : -1;
    ticks = (t0 >= 0 && t1 >= 0) ? t1 - t0 : -1;
    PASS(idle && spent < timeBound,
         "Q-B-0017 120 pictures settle within a bound of %.0f s, an upper bound far above the old "
         "app (took %.2f s)", timeBound, spent)
    PASS(ticks >= 0 && ticks < tickBound,
         "Q-B-0017 CPU spent stays under a bound of %ld ticks, far above the old app (used %ld)",
         tickBound, ticks)
    PASS([[client itemNamesInWindow: win] count] == 120, "Q-B-0017 all 120 items are listed")
    [client.app closeWindow: win];
    [client waitUntilIdle: 30.0];
  END_SET("Q-B-0017 burst of icon loads is bounded")

  [pool release];
  return 0;
}
