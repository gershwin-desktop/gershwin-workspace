/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A finished file operation drops the thumbnail entries of every path it
 * moved away or removed, and of everything inside a moved folder; a copy
 * keeps them (S-LOOK-408). */

#import "GWThumbnailStore.h"
#import "OpsTestSupport.h"
#import "Testing.h"
#include <stdlib.h>

static NSData *TinyPNG(void)
{
  static const unsigned char bytes[] = {
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44,
    0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1f,
    0x15, 0xc4, 0x89, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x60,
    0x00, 0x02, 0x00, 0x00, 0x05, 0x00, 0x01, 0xe9, 0xfa, 0xdc, 0xd8, 0x00, 0x00, 0x00, 0x00,
    0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82
  };
  return [NSData dataWithBytes:bytes length:sizeof(bytes)];
}

static GWThumbnailStore *Store;

static void Remember(NSString *path)
{
  [Store storePNG:TinyPNG() forSource:path kind:GWThumbnailKindThumbnail];
}

static BOOL Has(NSString *path)
{
  /* The raw entries: imagePathForSource also needs the source to exist. */
  return [[Store entries] objectForKey:path] != nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  /* The store of the application lives under the home folder. */
  setenv("HOME", [root fileSystemRepresentation], 1);
  Store = [GWThumbnailStore sharedStore];
  Store.writable = YES;
  Store.writeDelay = 0;
  NSString *src = P(root, @"src");
  NSString *dst = P(root, @"dst");
  MakeFolder(root, @"src");
  MakeFolder(root, @"dst");
  MakeFolder(src, @"dir");
  WriteFile(src, @"dir/inner.png", 20);
  for (NSString *name in @[ @"a.png", @"b.png", @"c.png", @"d.png", @"e.png", @"f.png" ]) {
    WriteFile(src, name, 20);
    Remember(P(src, name));
  }
  Remember(P(src, @"dir/inner.png"));
  GWOperationQueue *queue = MakeQueue(root);

  START_SET("S-LOOK-408 operations drop entries")
  Run(queue, GWOperationKindCopy, src, dst, @[ @"a.png" ], nil);
  PASS(Has(P(src, @"a.png")), "a copy leaves the entry of its source")
  Run(queue, GWOperationKindMove, src, dst, @[ @"b.png" ], nil);
  PASS(!Has(P(src, @"b.png")), "a move drops the entry of the old path")
  Run(queue, GWOperationKindMove, src, dst, @[ @"dir" ], nil);
  PASS(!Has(P(src, @"dir/inner.png")), "a moved folder drops the entries inside it")
  Run(queue, GWOperationKindTrash, src, @"", @[ @"c.png" ], nil);
  PASS(!Has(P(src, @"c.png")), "trashing drops the entry")
  Run(queue, GWOperationKindDelete, src, @"", @[ @"d.png" ], nil);
  PASS(!Has(P(src, @"d.png")), "deleting drops the entry")
  RunRequest(queue, [GWOperationRequest renameRequestFrom:P(src, @"e.png") to:P(src, @"e2.png")],
             nil, NULL);
  PASS(!Has(P(src, @"e.png")), "renaming drops the entry of the old name")
  PASS(Has(P(src, @"f.png")), "an untouched file keeps its entry")
  END_SET("S-LOOK-408 operations drop entries")

  RemoveFolder(root);
  [pool release];
  return 0;
}
