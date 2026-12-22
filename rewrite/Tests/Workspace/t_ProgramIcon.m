/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-SHELL-116: a program wears the program picture whether or not it has
 * the executable bit, and a plain file next to it keeps the document
 * picture whichever of the two was drawn first. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWIconLayout.h"
#import "Testing.h"

#include <sys/stat.h>

/* A 64-bit position-independent program header: enough to be told a
 * program (S-SHELL-115). */
static NSData *ProgramImage(void)
{
  NSMutableData *d = [NSMutableData dataWithLength:64 + 2 * 56 + 32];
  unsigned char *b = [d mutableBytes];
  memcpy(b,
         "\x7f"
         "ELF",
         4);
  b[4] = 2;
  b[5] = 1;
  b[6] = 1;
  b[16] = 3;  /* shared object */
  b[18] = 62; /* x86-64 */
  b[32] = 64; /* program headers right after the header */
  b[54] = 56;
  b[56] = 1;
  b[64] = 3; /* an interpreter, and no name of its own */
  return d;
}

static NSData *Picture(NSImage *image)
{
  return [image TIFFRepresentation];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-SHELL-116 program pictures")
  if (!StartApplicationServer()) {
    return 1;
  }
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"programicon-%d", getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:dir
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSString *notes = [dir stringByAppendingPathComponent:@"notes"];
  NSString *unmarked = [dir stringByAppendingPathComponent:@"unmarked"];
  NSString *marked = [dir stringByAppendingPathComponent:@"marked"];
  [@"some words, long enough to be read as more than a header would be\n"
      writeToFile:notes
       atomically:NO
         encoding:NSUTF8StringEncoding
            error:NULL];
  [ProgramImage() writeToFile:unmarked atomically:NO];
  [ProgramImage() writeToFile:marked atomically:NO];
  chmod([unmarked fileSystemRepresentation], 0644);
  chmod([marked fileSystemRepresentation], 0755);

  NSData *tool = Picture([NSImage imageNamed:@"common_UnknownTool"]);
  NSData *document = Picture([[NSWorkspace sharedWorkspace] iconForFile:notes]);
  PASS(tool != nil && document != nil && ![tool isEqual:document],
       "the theme has a program picture apart from the document one");

  /* The document first: a picture cached for it must not be handed to the
   * programs, whose names have no extension either. */
  GWItem *notesItem = [GWItem itemAtPath:notes];
  GWItem *unmarkedItem = [GWItem itemAtPath:unmarked];
  GWItem *markedItem = [GWItem itemAtPath:marked];
  PASS([Picture(GWIconForItem(notesItem, 48)) isEqual:document],
       "a file without extension that is no program wears the document picture");
  PASS([Picture(GWIconForItem(unmarkedItem, 48)) isEqual:tool],
       "a program without the executable bit wears the program picture");
  PASS([Picture(GWIconForItem(markedItem, 48)) isEqual:tool],
       "a program with the bit wears it too");
  PASS([Picture(GWIconForItem([GWItem itemAtPath:notes], 48)) isEqual:document],
       "and the document still wears its own after them");

  [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
  END_SET("S-SHELL-116 program pictures")
  [pool release];
  return 0;
}
