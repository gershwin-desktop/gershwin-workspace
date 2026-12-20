/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-A-0276: picture files are opened only when they are regular files,
 * and without blocking, because a device node or a FIFO named like a
 * picture can block the reader for ever. */

#import "GWThumbnails.h"
#import "Testing.h"
#include <signal.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

/* A real picture, made the way the thumbnails are: a small bitmap as PNG. */
static NSData *SmallPNG(void)
{
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                  pixelsWide:8
                                                                  pixelsHigh:8
                                                               bitsPerSample:8
                                                             samplesPerPixel:4
                                                                    hasAlpha:YES
                                                                    isPlanar:NO
                                                              colorSpaceName:NSCalibratedRGBColorSpace
                                                                 bytesPerRow:32
                                                                bitsPerPixel:32];
  memset([rep bitmapData], 0x80, 8 * 32);
  NSData *png = [rep representationUsingType:NSPNGFileType properties:@{}];
  [rep release];
  return png;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-A-0276 icons open only regular files, non-blocking")
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwthumb-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSString *plain = [root stringByAppendingPathComponent:@"plain.png"];
  NSString *fifo = [root stringByAppendingPathComponent:@"pipe.png"];
  [SmallPNG() writeToFile:plain atomically:NO];
  PASS(mkfifo([fifo fileSystemRepresentation], 0600) == 0, "a FIFO named like a picture is made")
  PASS([GWThumbnails reducedImageOfPath:plain pixels:64] != nil, "a regular picture is read")
  fflush(NULL);
  pid_t pid = fork();
  if (pid == 0) {
    /* A reader that blocks here never comes back; the parent kills it. */
    [GWThumbnails reducedImageOfPath:fifo pixels:64];
    _exit(0);
  }
  BOOL returned = NO;
  int status = 0;
  for (int i = 0; i < 40 && !returned; i++) {
    returned = waitpid(pid, &status, WNOHANG) == pid;
    if (!returned) {
      usleep(50000);
    }
  }
  if (!returned) {
    kill(pid, SIGKILL);
    waitpid(pid, &status, 0);
  }
  PASS(returned, "reading a FIFO that has no writer returns instead of blocking")
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("Q-A-0276 icons open only regular files, non-blocking")

  [pool release];
  return 0;
}
