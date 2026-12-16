/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Copies to a volume that refuses extended attributes carry them in the
 * "._" sidecar, together with what the source's own sidecar holds, and the
 * copy is no error then (S-OPS-302, T-041). */

#import "GSAppleDouble.h"
#import "GWExtendedAttributes.h"
#import "GWFileCopier.h"
#import "OpsTestSupport.h"
#import "Testing.h"

static BOOL SetAttribute(NSString *path, const char *name, NSData *value)
{
  return GWXattrSet([path fileSystemRepresentation], name, [value bytes], [value length]) == 0;
}

static NSData *Bytes(NSString *text)
{
  return [text dataUsingEncoding:NSUTF8StringEncoding];
}

static GSAppleDouble *SidecarOf(NSString *path)
{
  NSData *data = [NSData dataWithContentsOfFile:GWSidecarPath(path)];
  return data != nil ? [[[GSAppleDouble alloc] initWithData:data] autorelease] : nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  NSString *src = P(root, @"src");
  NSString *dst = P(root, @"dst");
  GWOperationQueue *queue = MakeQueue(root);
  NSMutableData *info = [NSMutableData dataWithLength:32];
  ((unsigned char *)[info mutableBytes])[9] = 0x0C; /* label Red */
  MakeFolder(root, @"src");
  MakeFolder(root, @"dst");
  MakeFolder(src, @"tree");
  WriteText(P(src, @"a.txt"), @"alpha");
  WriteText(P(src, @"tree/!b.txt"), @"beta");

  BOOL xattrs = SetAttribute(P(src, @"a.txt"), "user.com.apple.FinderInfo", info) &&
                SetAttribute(P(src, @"a.txt"), "user.org.example.note", Bytes(@"mine")) &&
                SetAttribute(P(src, @"tree/!b.txt"), "user.org.example.note", Bytes(@"b"));
  /* "!b.txt" sorts before its sidecar, which is copied after it then. */
  GSAppleDouble *own = [[GSAppleDouble new] autorelease];
  [own setXattr:Bytes(@"side") forKey:@"org.example.side"];
  [[own appleDoubleData] writeToFile:P(src, @"tree/._!b.txt") atomically:NO];

  if (!xattrs) {
    PASS(1, "no user attributes here; nothing to check")
  }
  else {
    GWXattrSetRefusedForTesting(YES);
    ScriptedDelegate *d = [[ScriptedDelegate new] autorelease];
    GWOperation *op = Run(queue, GWOperationKindCopy, src, dst, @[ @"a.txt", @"tree" ], d);
    GWXattrSetRefusedForTesting(NO);

    START_SET("a refused destination")
    PASS(op != nil && op.state == GWOperationStateDone && [d.errors count] == 0,
         "the copy ends without an error")
    GSAppleDouble *a = SidecarOf(P(dst, @"a.txt"));
    PASS_EQUAL([a finderInfo], info, "the Finder information is in the sidecar")
    PASS_EQUAL([[a extendedAttributes] objectForKey:@"org.example.note"], Bytes(@"mine"),
               "so is every other attribute")
    GSAppleDouble *b = SidecarOf(P(dst, @"tree/!b.txt"));
    PASS_EQUAL([[b extendedAttributes] objectForKey:@"org.example.note"], Bytes(@"b"),
               "an item inside a folder has its attributes in its sidecar")
    PASS_EQUAL([[b extendedAttributes] objectForKey:@"org.example.side"], Bytes(@"side"),
               "together with what its own sidecar held")
    END_SET("a refused destination")
  }

  RemoveFolder(root);
  [pool release];
  return 0;
}
