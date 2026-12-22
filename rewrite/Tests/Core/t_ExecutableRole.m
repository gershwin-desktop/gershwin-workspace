/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-SHELL-115 and S-SHELL-116: an ELF file is known by its header as a
 * program, a shared library, an object file or a core dump, whatever its
 * name and its permissions, and its kind says so. */

#import "CoreTestSupport.h"
#import "GWExecutableRole.h"
#import "GWItem.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

#include <sys/stat.h>

enum { Interp = 3, Dynamic = 2, Load = 1 };

/* Writes value at offset in the byte order and width given. */
static void Put(NSMutableData *data, NSUInteger offset, unsigned long long value, int width,
                BOOL little)
{
  if ([data length] < offset + width) {
    [data setLength:offset + width];
  }
  unsigned char *b = [data mutableBytes];
  for (int i = 0; i < width; i++) {
    int shift = little ? i : width - 1 - i;
    b[offset + i] = (unsigned char)(value >> (8 * shift));
  }
}

/* An ELF image of the given class (64 or 32 bit), order and type, with
 * the program headers listed (types) and, when tags is not nil, a dynamic
 * section holding these tag and value pairs. */
static NSData *Image(BOOL wide, BOOL little, unsigned type, NSArray *segments, NSArray *tags)
{
  NSMutableData *d = [NSMutableData dataWithLength:wide ? 64 : 52];
  unsigned char *b = [d mutableBytes];
  memcpy(b,
         "\x7f"
         "ELF",
         4);
  b[4] = wide ? 2 : 1;
  b[5] = little ? 1 : 2;
  b[6] = 1;
  Put(d, 16, type, 2, little);
  Put(d, 18, 62, 2, little);
  NSUInteger phoff = wide ? 64 : 52, phentsize = wide ? 56 : 32;
  NSUInteger count = [segments count] + (tags != nil ? 1 : 0);
  NSUInteger dynoff = phoff + count * phentsize + 40;
  NSUInteger entry = wide ? 16 : 8;
  NSUInteger dynsize = ([tags count] / 2 + 1) * entry;
  Put(d, wide ? 32 : 28, phoff, wide ? 8 : 4, little);
  Put(d, wide ? 54 : 42, phentsize, 2, little);
  Put(d, wide ? 56 : 44, count, 2, little);
  NSUInteger at = phoff;
  [d setLength:phoff + count * phentsize];
  for (NSNumber *segment in segments) {
    Put(d, at, [segment unsignedIntValue], 4, little);
    at += phentsize;
  }
  if (tags != nil) {
    Put(d, at, Dynamic, 4, little);
    Put(d, at + (wide ? 8 : 4), dynoff, wide ? 8 : 4, little);
    Put(d, at + (wide ? 32 : 16), dynsize, wide ? 8 : 4, little);
    NSUInteger e = dynoff;
    for (NSUInteger i = 0; i + 1 < [tags count]; i += 2) {
      Put(d, e, [[tags objectAtIndex:i] unsignedLongLongValue], wide ? 8 : 4, little);
      Put(d, e + entry / 2, [[tags objectAtIndex:i + 1] unsignedLongLongValue], wide ? 8 : 4,
          little);
      e += entry;
    }
    Put(d, e, 0, (int)entry, little); /* DT_NULL */
  }
  return d;
}

static GWExecutableRole RoleOf(NSData *image)
{
  return GWExecutableRoleOfImage(^NSData *(unsigned long long offset, NSUInteger length) {
    if (offset >= [image length]) {
      return nil;
    }
    NSUInteger n = MIN(length, [image length] - (NSUInteger)offset);
    return [image subdataWithRange:NSMakeRange((NSUInteger)offset, n)];
  });
}

static NSString *KindOf(NSString *path)
{
  GWItem *item = [GWItem itemAtPath:path];
  return item.kindDescription;
}

static GWExecutableFacts Facts(GWExecutableRole role)
{
  GWExecutableFacts facts;
  memset(&facts, 0, sizeof facts);
  facts.role = role;
  facts.owned = YES;
  return facts;
}

static GWExecutableOpening Decide(GWExecutableFacts facts)
{
  return GWDecideExecutableOpening(facts);
}

static void DecisionTests(void)
{
  START_SET("what opening does (S-SHELL-117, S-SHELL-118)")
  GWExecutableFacts f = Facts(GWExecutableRoleNone);
  PASS(Decide(f) == GWExecutableOpeningAsDocument, "a file that is no ELF file is a document");
  f.anyMarked = f.ownerMarked = f.runnable = YES;
  PASS(Decide(f) == GWExecutableOpeningAsDocument, "whatever its bits");

  f = Facts(GWExecutableRoleProgram);
  PASS(Decide(f) == GWExecutableOpeningAskToMark,
       "an owned program without its bit asks to be marked");
  f.readOnlyVolume = YES;
  PASS(Decide(f) == GWExecutableOpeningReadOnly, "on a read-only volume it cannot be marked");
  f = Facts(GWExecutableRoleProgram);
  f.claimed = YES;
  PASS(Decide(f) == GWExecutableOpeningAskToMark,
       "a program is never handed to an application that claims its name");
  f = Facts(GWExecutableRoleProgram);
  f.owned = NO;
  PASS(Decide(f) == GWExecutableOpeningNotOwner,
       "a program of someone else without any bit cannot be marked by the user");
  f.anyMarked = YES;
  PASS(Decide(f) == GWExecutableOpeningNotAllowed,
       "one whose bit is not the user's is not allowed to run");
  f = Facts(GWExecutableRoleProgram);
  f.anyMarked = f.ownerMarked = YES;
  PASS(Decide(f) == GWExecutableOpeningNotAllowed,
       "a marked program the system does not let run (a volume without programs) is not offered "
       "a mark it has");
  f.runnable = YES;
  PASS(Decide(f) == GWExecutableOpeningRun, "a marked program that may run runs");
  f.anyMarked = YES;
  f.ownerMarked = NO;
  PASS(Decide(f) == GWExecutableOpeningRun, "the system's check decides, not the bits");

  f = Facts(GWExecutableRoleProgram);
  f.foreign = YES;
  PASS(Decide(f) == GWExecutableOpeningRefuseForeign,
       "a foreign program without its bit is refused, not offered a mark");
  f.runnable = f.anyMarked = f.ownerMarked = YES;
  PASS(Decide(f) == GWExecutableOpeningRefuseForeign, "and so is one with it");

  GWExecutableRole others[] = { GWExecutableRoleLibrary, GWExecutableRoleObject,
                                GWExecutableRoleCoreDump };
  for (int i = 0; i < 3; i++) {
    f = Facts(others[i]);
    PASS(Decide(f) == GWExecutableOpeningNotAProgram, "role %d is no program to run", i);
    f.runnable = f.anyMarked = f.ownerMarked = YES;
    PASS(Decide(f) == GWExecutableOpeningNotAProgram, "role %d is not run even when marked", i);
    f.claimed = YES;
    PASS(Decide(f) == GWExecutableOpeningInApplication,
         "role %d opens in the application that claims it", i);
    f.foreign = YES;
    PASS(Decide(f) == GWExecutableOpeningInApplication,
         "role %d of another system still opens there: it is not run", i);
  }
  END_SET("what opening does (S-SHELL-117, S-SHELL-118)")

  START_SET("texts (S-SHELL-117, S-SHELL-118)")
  PASS_EQUAL(
      GWExecutableOpeningMessage(GWExecutableOpeningAskToMark, @"tool", GWExecutableRoleProgram),
      @"\"tool\" is a program, but it cannot be opened because it is not marked as "
      @"executable.\n\nDo you want to mark it as executable for its owner and open it? "
      @"Only open programs that come from a source you trust.",
      "the question");
  PASS_EQUAL(GWMarkExecutableButton, @"Mark as Executable and Open", "its button");
  PASS_EQUAL(
      GWExecutableOpeningMessage(GWExecutableOpeningNotOwner, @"tool", GWExecutableRoleProgram),
      @"\"tool\" is a program, but it cannot be opened because it is not marked as "
      @"executable, and only its owner can change that.",
      "not the owner");
  PASS_EQUAL(
      GWExecutableOpeningMessage(GWExecutableOpeningReadOnly, @"tool", GWExecutableRoleProgram),
      @"\"tool\" is a program, but it cannot be opened because it is not marked as "
      @"executable, and the volume it is on is read-only.",
      "read-only");
  PASS_EQUAL(
      GWExecutableOpeningMessage(GWExecutableOpeningNotAllowed, @"tool", GWExecutableRoleProgram),
      @"\"tool\" is a program, but you are not allowed to run it, or the volume it is on "
      @"does not allow programs to run.",
      "not allowed");
  PASS_EQUAL(GWExecutableOpeningMessage(GWExecutableOpeningNotAProgram, @"libx.so",
                                        GWExecutableRoleLibrary),
             @"\"libx.so\" is a shared library, not a program, and cannot be opened.", "library");
  PASS_EQUAL(
      GWExecutableOpeningMessage(GWExecutableOpeningNotAProgram, @"x.o", GWExecutableRoleObject),
      @"\"x.o\" is an object file, not a program, and cannot be opened.", "object");
  PASS_EQUAL(
      GWExecutableOpeningMessage(GWExecutableOpeningNotAProgram, @"core", GWExecutableRoleCoreDump),
      @"\"core\" is a core dump, not a program, and cannot be opened.", "core dump");
  PASS(GWExecutableOpeningMessage(GWExecutableOpeningRun, @"tool", GWExecutableRoleProgram) == nil,
       "running has no text");
  PASS_EQUAL(GWMarkExecutableFailedMessage(@"tool", @"Operation not permitted"),
             @"\"tool\" could not be marked as executable: Operation not permitted.",
             "marking failed");
  END_SET("texts (S-SHELL-117, S-SHELL-118)")
}

static void FileTests(NSString *dir, NSString *program)
{
  /* Part of the set of files and kinds (S-SHELL-117, S-SHELL-119). */
  chmod([program fileSystemRepresentation], 0640);
  GWExecutableFacts f = GWExecutableFactsOfFile(program, GWExecutableRoleProgram);
  PASS(f.role == GWExecutableRoleProgram && f.owned && !f.ownerMarked && !f.anyMarked &&
           !f.runnable && !f.readOnlyVolume && !f.claimed && !f.foreign,
       "an owned program without bits is told so");
  NSString *error = nil;
  PASS(GWMarkOwnerExecutable(program, &error), "the owner's bit can be set");
  struct stat info;
  stat([program fileSystemRepresentation], &info);
  PASS((info.st_mode & 07777) == 0740, "only the owner's bit is added (mode %o)",
       (unsigned)(info.st_mode & 07777));
  f = GWExecutableFactsOfFile(program, GWExecutableRoleProgram);
  PASS(f.ownerMarked && f.anyMarked && f.runnable, "after which it is marked and may run");
  PASS(!GWMarkOwnerExecutable([dir stringByAppendingPathComponent:@"gone"], &error) &&
           [error length] > 0,
       "a file that is gone cannot be marked, and the reason is given");
  if (geteuid() != 0 && [[NSFileManager defaultManager] fileExistsAtPath:@"/bin/true"]) {
    f = GWExecutableFactsOfFile(@"/bin/true", GWExecutableRoleProgram);
    PASS(!f.owned && f.anyMarked && f.runnable, "a system program is not the user's but runs");
  }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSArray *none = @[];
  NSNumber *soname = @14, *flags1 = @0x6ffffffbULL, *pie = @0x08000000ULL;

  START_SET("roles by header (S-SHELL-115)")
  PASS(RoleOf(Image(YES, YES, 2, @[ @(Load) ], nil)) == GWExecutableRoleProgram,
       "a fixed-address program is a program");
  PASS(RoleOf(Image(YES, YES, 3, @[ @(Interp), @(Load) ], @[ @1, @1 ])) == GWExecutableRoleProgram,
       "a shared object with an interpreter and no name of its own is a program");
  PASS(RoleOf(Image(YES, YES, 3, @[ @(Interp), @(Load) ], @[ flags1, pie ])) ==
           GWExecutableRoleProgram,
       "a position-independent program says so in its flags");
  PASS(RoleOf(Image(YES, YES, 3, @[ @(Load) ], @[ flags1, pie ])) == GWExecutableRoleProgram,
       "a static position-independent program has no interpreter and is still a program");
  PASS(RoleOf(Image(YES, YES, 3, @[ @(Load) ], @[ soname, @1 ])) == GWExecutableRoleLibrary,
       "a shared object with a name of its own is a library");
  PASS(RoleOf(Image(YES, YES, 3, @[ @(Interp), @(Load) ], @[ soname, @1 ])) ==
           GWExecutableRoleLibrary,
       "a library that can also run (it has an interpreter) is still a library");
  PASS(RoleOf(Image(YES, YES, 3, @[ @(Load) ], @[ @1, @1 ])) == GWExecutableRoleLibrary,
       "a shared object without interpreter or flags is a library");
  PASS(RoleOf(Image(YES, YES, 3, none, nil)) == GWExecutableRoleLibrary,
       "a shared object without program headers is a library");
  PASS(RoleOf(Image(YES, YES, 1, none, nil)) == GWExecutableRoleObject,
       "a relocatable file is an object file");
  PASS(RoleOf(Image(YES, YES, 4, @[ @(Load) ], nil)) == GWExecutableRoleCoreDump,
       "a core file is a core dump");
  PASS(RoleOf(Image(NO, NO, 2, @[ @(Load) ], nil)) == GWExecutableRoleProgram,
       "a 32-bit big-endian program is read in its own order");
  PASS(RoleOf(Image(NO, NO, 3, @[ @(Interp) ], @[ flags1, pie ])) == GWExecutableRoleProgram,
       "and so are its program headers and dynamic section");
  PASS(RoleOf(Image(NO, YES, 3, @[ @(Load) ], @[ soname, @1 ])) == GWExecutableRoleLibrary,
       "a 32-bit library is a library");
  END_SET("roles by header (S-SHELL-115)")

  START_SET("not ELF or damaged (S-SHELL-115)")
  PASS(RoleOf([@"#!/bin/sh\necho hi\n" dataUsingEncoding:NSUTF8StringEncoding]) ==
           GWExecutableRoleNone,
       "a script is no ELF file");
  PASS(RoleOf([NSData data]) == GWExecutableRoleNone, "an empty file is none");
  NSMutableData *shortImage = [[Image(YES, YES, 2, none, nil) mutableCopy] autorelease];
  [shortImage setLength:20];
  PASS(RoleOf(shortImage) == GWExecutableRoleNone, "a cut header is none");
  NSMutableData *badClass = [[Image(YES, YES, 2, none, nil) mutableCopy] autorelease];
  ((unsigned char *)[badClass mutableBytes])[4] = 7;
  PASS(RoleOf(badClass) == GWExecutableRoleNone, "an unknown class byte is none");
  PASS(RoleOf(Image(YES, YES, 0xfe00, none, nil)) == GWExecutableRoleNone,
       "a type of a single system is none");
  NSMutableData *wild =
      [[Image(YES, YES, 3, @[ @(Load) ], @[ soname, @1 ]) mutableCopy] autorelease];
  Put(wild, 32, 0x7fffffffffffULL, 8, YES); /* program headers far past the end */
  PASS(RoleOf(wild) == GWExecutableRoleLibrary,
       "a shared object whose program headers cannot be read is a library, not a program");
  NSMutableData *many = [[Image(YES, YES, 3, @[ @(Interp) ], nil) mutableCopy] autorelease];
  Put(many, 56, 65535, 2, YES);
  PASS(RoleOf(many) == GWExecutableRoleProgram,
       "an absurd count of program headers reads only what is there");
  END_SET("not ELF or damaged (S-SHELL-115)")

  START_SET("files and kinds (S-SHELL-115, S-SHELL-116)")
  NSString *dir = MakeTempFolder();
  NSString *program = [dir stringByAppendingPathComponent:@"tool"];
  NSString *library = [dir stringByAppendingPathComponent:@"libthing.so"];
  NSString *object = [dir stringByAppendingPathComponent:@"thing.o"];
  NSString *core = [dir stringByAppendingPathComponent:@"core"];
  NSString *text = [dir stringByAppendingPathComponent:@"notes"];
  NSString *script = [dir stringByAppendingPathComponent:@"run"];
  [Image(YES, YES, 3, @[ @(Interp), @(Load) ], @[ flags1, pie ]) writeToFile:program atomically:NO];
  [Image(YES, YES, 3, @[ @(Load) ], @[ soname, @1 ]) writeToFile:library atomically:NO];
  [Image(YES, YES, 1, none, nil) writeToFile:object atomically:NO];
  [Image(YES, YES, 4, @[ @(Load) ], nil) writeToFile:core atomically:NO];
  [@"hello\n" writeToFile:text atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  [@"#!/bin/sh\n" writeToFile:script atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  chmod([program fileSystemRepresentation], 0644);
  chmod([script fileSystemRepresentation], 0755);

  PASS(GWExecutableRoleOfFile(program) == GWExecutableRoleProgram,
       "a program without the executable bit is read as a program");
  PASS(GWExecutableRoleOfFile(dir) == GWExecutableRoleNone, "a folder is none");
  PASS(GWExecutableRoleOfFile([dir stringByAppendingPathComponent:@"missing"]) ==
           GWExecutableRoleNone,
       "a missing file is none");
  PASS_EQUAL(KindOf(program), @"Executable",
             "a program without the executable bit is of kind Executable");
  PASS_EQUAL(KindOf(library), @"Shared Library", "a library is of kind Shared Library");
  PASS_EQUAL(KindOf(object), @"Object File", "an object file is of kind Object File");
  PASS_EQUAL(KindOf(core), @"Core Dump", "a core file is of kind Core Dump");
  PASS_EQUAL(KindOf(text), @"Document", "a text file without extension stays a document");
  PASS_EQUAL(KindOf(script), @"Executable", "a script with the bit stays Executable");
  chmod([library fileSystemRepresentation], 0755);
  PASS_EQUAL(KindOf(library), @"Shared Library",
             "a library with the executable bit is still a Shared Library");
  GWItem *item = [GWItem itemAtPath:program];
  PASS(item.executableRole == GWExecutableRoleProgram, "the item knows its role");
  GWItem *notes = [GWItem itemAtPath:text];
  PASS(notes.executableRole == GWExecutableRoleNone, "and a text file has none");
  PASS(GWExecutableRoleKind(GWExecutableRoleNone) == nil, "no role has no kind");

  /* Real binaries of this system, where they are where Linux keeps them. */
  NSDictionary *real = @{
    @"/bin/true" : @(GWExecutableRoleProgram),
    @"/sbin/ldconfig" : @(GWExecutableRoleProgram),
    @"/lib/x86_64-linux-gnu/libm.so.6" : @(GWExecutableRoleLibrary),
    @"/lib/x86_64-linux-gnu/libc.so.6" : @(GWExecutableRoleLibrary)
  };
  for (NSString *path in real) {
    if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
      PASS(GWExecutableRoleOfFile(path) == [[real objectForKey:path] integerValue],
           "%s is told right", [path UTF8String]);
    }
  }
  FileTests(dir, program);
  RemoveFolder(dir);
  END_SET("files and kinds (S-SHELL-115, S-SHELL-116)")

  DecisionTests();
  [pool release];
  return 0;
}
