/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Alias.m - Make Alias writes the alias as metadata and leaves the data
 * fork empty (Q-A-0132); the stored path is relative to the volume's mount
 * point (Q-A-0128).  The alias data is read back from the "user.com.apple"
 * extended attributes, the Linux form of the Finder info and resource
 * fork; other systems skip. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPClient.h"
#import "ItemsSupport.h"
#if defined(__linux__)
#import <sys/xattr.h>
#endif

static uint32_t be32(const unsigned char *p)
{
  return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

static uint16_t be16(const unsigned char *p)
{
  return (uint16_t)((p[0] << 8) | p[1]);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  WTPClient *client;

  START_SET("Items: alias creation")
#if defined(__linux__)
    NSString *root, *target, *alias;
    NSNumber *win;
    NSDictionary *answer;
    NSData *info, *fork;
    NSString *posix = nil, *mount = nil;
    const unsigned char *b;
    size_t n;
    uint32_t dataOff, resLen;
    NSUInteger pos;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }

    root = ItemsTempRoot(@"alias");
    target = [root stringByAppendingPathComponent: @"original.txt"];
    alias = [root stringByAppendingPathComponent: @"original alias.txt"];
    ItemsWrite(target, @"content");
    win = ItemsOpen(client, root);
    [client.app selectItems: [NSArray arrayWithObject: @"original.txt"] inWindow: win];
    [client waitUntilIdle: 20.0];
    answer = [client.app performMenuItem: @"File > Make Alias"];
    PASS([WTPClient succeeded: answer], "File > Make Alias is performed (%s)", WTPStr([answer objectForKey: WTPKeyError]))
    [client waitUntilIdle: 20.0];
    PASS(ITEMS_WAIT([fm fileExistsAtPath: alias], 5.0), "the alias file appears next to the original")
    if (![fm fileExistsAtPath: alias])
      {
        ItemsClose(client, win);
        SKIP("no alias file was created")
      }

    ITEMS_WAIT(getxattr([alias fileSystemRepresentation], "user.com.apple.ResourceFork", NULL, 0) > 0, 5.0);
    PASS([[[fm attributesOfItemAtPath: alias error: NULL] objectForKey: NSFileSize] unsignedLongLongValue] == 0,
         "Q-A-0132 the alias data fork stays empty")
    n = (size_t)getxattr([alias fileSystemRepresentation], "user.com.apple.FinderInfo", NULL, 0);
    PASS(n == 32, "Q-A-0132 the Finder info is stored as an extended attribute (%ld bytes)", (long)n)
    info = [NSMutableData dataWithLength: n == (size_t)-1 ? 0 : n];
    if (n != (size_t)-1)
      {
        getxattr([alias fileSystemRepresentation], "user.com.apple.FinderInfo", (void *)[info bytes], n);
      }
    PASS([info length] >= 8 && memcmp([info bytes], "alis", 4) == 0, "Q-A-0132 the Finder info marks the file as an alias")
    n = (size_t)getxattr([alias fileSystemRepresentation], "user.com.apple.ResourceFork", NULL, 0);
    PASS(n != (size_t)-1 && n > 0x100, "Q-A-0132 the alias record is stored in the resource fork attribute (%ld bytes)", (long)n)
    fork = [NSMutableData dataWithLength: n == (size_t)-1 ? 0 : n];
    if (n != (size_t)-1)
      {
        getxattr([alias fileSystemRepresentation], "user.com.apple.ResourceFork", (void *)[fork bytes], n);
      }

    /* The first resource holds the record: version 2, then the tag list from byte 150. */
    b = [fork bytes];
    if ([fork length] > 0x200)
      {
        dataOff = be32(b);
        resLen = be32(b + dataOff);
        if (dataOff + 4 + resLen <= [fork length] && resLen > 150 && be16(b + dataOff + 4 + 6) == 2)
          {
            const unsigned char *rec = b + dataOff + 4;

            PASS(be16(rec + 4) == resLen, "the alias record size matches its resource")
            pos = 150;
            while (pos + 4 <= resLen)
              {
                uint16_t tag = be16(rec + pos), len = be16(rec + pos + 2);

                if (tag == 0xffff || pos + 4 + len > resLen)
                  {
                    break;
                  }
                if (tag == 0x12)
                  {
                    posix = [[[NSString alloc] initWithBytes: rec + pos + 4 length: len encoding: NSUTF8StringEncoding] autorelease];
                  }
                else if (tag == 0x13)
                  {
                    mount = [[[NSString alloc] initWithBytes: rec + pos + 4 length: len encoding: NSUTF8StringEncoding] autorelease];
                  }
                pos += 4 + len + (len & 1);
              }
          }
      }
    PASS(posix != nil && mount != nil, "Q-A-0128 the record carries a POSIX path tag and a mount point tag (%s, %s)",
         WTPStr(posix), WTPStr(mount))
    if (posix != nil && mount != nil)
      {
        NSString *joined = [mount isEqual: @"/"] ? [@"/" stringByAppendingString: posix] : [mount stringByAppendingString: posix];

        PASS([joined isEqual: target], "Q-A-0128 mount point plus stored path rebuilds the target (%s + %s)", WTPStr(mount), WTPStr(posix))
        if ([mount isEqual: @"/"])
          {
            PASS(![posix hasPrefix: @"/"], "Q-A-0128 on the startup volume the stored path has no leading slash")
          }
        else
          {
            PASS([posix hasPrefix: @"/"], "Q-A-0128 on another volume the stored path keeps its leading slash")
          }
      }
    ItemsClose(client, win);
    [fm removeItemAtPath: root error: NULL];
#else
    SKIP("alias metadata is read through Linux extended attributes")
#endif
  END_SET("Items: alias creation")

  [pool release];
  return 0;
}
