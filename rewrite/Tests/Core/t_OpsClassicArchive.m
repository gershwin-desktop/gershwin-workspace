/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Extract of a classic archive: unar expands it beside itself, and the items
 * keep their type, creator and resource fork.  Skipped without unar. */

#import "GWArchiving.h"
#import "GWClassicFile.h"
#import "OpsTestSupport.h"
#import "Testing.h"

/* The check MacBinary II puts over its header. */
static uint16_t Check(const uint8_t *p, size_t length)
{
  uint16_t crc = 0;
  for (size_t i = 0; i < length; i++) {
    crc ^= (uint16_t)(p[i] << 8);
    for (int b = 0; b < 8; b++) {
      crc = (crc & 0x8000) ? (uint16_t)((crc << 1) ^ 0x1021) : (uint16_t)(crc << 1);
    }
  }
  return crc;
}

static NSData *MacBinary(const char *name, const char *type, NSData *content, NSData *fork)
{
  uint8_t h[128] = { 0 };
  h[1] = (uint8_t)strlen(name);
  memcpy(h + 2, name, strlen(name));
  memcpy(h + 65, type, 4);
  memcpy(h + 69, "ttxt", 4);
  /* Lengths of the data and resource forks, at 83 and 87. */
  h[84] = (uint8_t)([content length] >> 16);
  h[85] = (uint8_t)([content length] >> 8);
  h[86] = (uint8_t)[content length];
  h[88] = (uint8_t)([fork length] >> 16);
  h[89] = (uint8_t)([fork length] >> 8);
  h[90] = (uint8_t)[fork length];
  h[122] = 129;
  h[123] = 129;
  uint16_t crc = Check(h, 124);
  h[124] = (uint8_t)(crc >> 8);
  h[125] = (uint8_t)crc;
  NSMutableData *file = [NSMutableData dataWithBytes:h length:128];
  [file appendData:content];
  [file increaseLengthBy:(128 - [content length] % 128) % 128];
  [file appendData:fork];
  [file increaseLengthBy:(128 - [fork length] % 128) % 128];
  return file;
}

static GWOperation *Extract(GWOperationQueue *queue, NSString *folder, NSString *name)
{
  ScriptedDelegate *delegate = [[ScriptedDelegate new] autorelease];
  GWOperation *op = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindExtract
                                                                   source:folder
                                                              destination:folder
                                                                    names:@[ name ]]
                             delegate:delegate
                                error:NULL];
  if (op != nil) {
    SpinUntilDone(@[ op ], 120);
  }
  return op;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  GWOperationQueue *queue = MakeQueue(root);

  START_SET("classic archives")
  if (GWArchiveToolPath(@"unar", nil) == nil || GWArchiveToolPath(@"lsar", nil) == nil) {
    SKIP("unar is not installed")
  }
  NSData *content = [@"hello" dataUsingEncoding:NSASCIIStringEncoding];
  NSData *fork = [@"a resource fork" dataUsingEncoding:NSASCIIStringEncoding];
  MakeFolder(root, @"a");
  NSString *folder = P(root, @"a");
  [MacBinary("Game", "APPL", content, fork) writeToFile:P(folder, @"Game.bin") atomically:NO];
  GWOperation *op = Extract(queue, folder, @"Game.bin");
  PASS(op != nil && op.error == nil, "MacBinary expands (%s)",
       [[op.error localizedDescription] UTF8String]);
  NSString *game = P(folder, @"Game");
  PASS_EQUAL([NSData dataWithContentsOfFile:game], content, "the lone file is put beside it");
  PASS(GWClassicRoleOfFile(game) == GWClassicRoleApplication, "with its type");
  PASS_EQUAL(GWClassicResourceFork(game), fork, "and its resource fork");
  PASS(Exists(P(folder, @"Game.bin")), "the archive stays");

  [MacBinary("Notes", "TEXT", content, [NSData data]) writeToFile:P(folder, @"Notes.bin")
                                                       atomically:NO];
  Extract(queue, folder, @"Notes.bin");
  PASS(GWClassicRoleOfFile(P(folder, @"Notes")) == GWClassicRoleDocument,
       "a file with no resource fork keeps its type");
  Extract(queue, folder, @"Notes.bin");
  PASS(Exists(P(folder, @"Notes 2")), "nothing is replaced");

  [MacBinary("Tool", "APPL", [NSData data], fork) writeToFile:P(folder, @"Tool.bin") atomically:NO];
  Extract(queue, folder, @"Tool.bin");
  PASS(Exists(P(folder, @"Tool")) &&
           GWClassicRoleOfFile(P(folder, @"Tool")) == GWClassicRoleApplication &&
           [GWClassicResourceFork(P(folder, @"Tool")) isEqual:fork],
       "an application that is all resources is there");

  WriteText(P(folder, @"broken.sit"), @"not an archive");
  op = Extract(queue, folder, @"broken.sit");
  PASS(op.error != nil && !Exists(P(folder, @"broken")), "a damaged archive leaves nothing");
  END_SET("classic archives")

  RemoveFolder(root);
  [pool release];
  return 0;
}
