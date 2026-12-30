/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWExecutableRole.h"
#import "GWLocalization.h"

#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <unistd.h>

/* The ELF values read here (System V ABI). */
enum {
  TypeRelocatable = 1,
  TypeExecutable = 2,
  TypeShared = 3,
  TypeCore = 4,
  SegmentDynamic = 2,
  SegmentInterpreter = 3,
  TagNull = 0,
  TagSoname = 14
};
static const unsigned long long TagFlags1 = 0x6ffffffbULL;
static const unsigned long long FlagPIE = 0x08000000ULL;

/* Bounds that keep a damaged or hostile header from making us read much:
 * real files have a few dozen program headers and a dynamic section of a
 * few hundred bytes. */
static const NSUInteger MaxSegments = 256;
static const NSUInteger MaxDynamicBytes = (NSUInteger)64 * 1024;

static unsigned long long Number(NSData *data, NSUInteger offset, NSUInteger width, BOOL little)
{
  const unsigned char *b = [data bytes];
  if (offset + width > [data length]) {
    return 0;
  }
  unsigned long long value = 0;
  for (NSUInteger i = 0; i < width; i++) {
    unsigned char byte = little ? b[offset + width - 1 - i] : b[offset + i];
    value = (value << 8) | byte;
  }
  return value;
}

/* What the dynamic section of a shared object says: whether it is flagged
 * a position-independent program and whether it names itself. */
static void ReadDynamic(GWExecutableReader read, unsigned long long offset, unsigned long long size,
                        BOOL wide, BOOL little, BOOL *pie, BOOL *named)
{
  NSData *section = read(offset, (NSUInteger)MIN(size, (unsigned long long)MaxDynamicBytes));
  NSUInteger word = wide ? 8 : 4;
  for (NSUInteger at = 0; at + 2 * word <= [section length]; at += 2 * word) {
    unsigned long long tag = Number(section, at, word, little);
    unsigned long long value = Number(section, at + word, word, little);
    if (tag == TagNull) {
      break;
    }
    if (tag == TagSoname) {
      *named = YES;
    }
    if (tag == TagFlags1 && (value & FlagPIE) != 0) {
      *pie = YES;
    }
  }
}

/* A shared object is a program when it says it is a position-independent
 * program, else when it asks for an interpreter and has no name of its
 * own; a library with an interpreter (the C library, which prints its
 * version when run) has one.  Anything else is a library. */
static GWExecutableRole RoleOfSharedObject(GWExecutableReader read, NSData *head, BOOL wide,
                                           BOOL little)
{
  unsigned long long phoff = Number(head, wide ? 32 : 28, wide ? 8 : 4, little);
  NSUInteger entsize = (NSUInteger)Number(head, wide ? 54 : 42, 2, little);
  NSUInteger count = MIN((NSUInteger)Number(head, wide ? 56 : 44, 2, little), MaxSegments);
  NSUInteger least = wide ? 56 : 32;
  if (phoff == 0 || entsize < least || entsize > 4 * least || count == 0) {
    return GWExecutableRoleLibrary;
  }
  NSData *table = read(phoff, entsize * count);
  BOOL interpreter = NO, pie = NO, named = NO;
  for (NSUInteger at = 0; at + least <= [table length]; at += entsize) {
    unsigned long long type = Number(table, at, 4, little);
    if (type == SegmentInterpreter) {
      interpreter = YES;
    }
    else if (type == SegmentDynamic) {
      unsigned long long offset = Number(table, at + (wide ? 8 : 4), wide ? 8 : 4, little);
      unsigned long long size = Number(table, at + (wide ? 32 : 16), wide ? 8 : 4, little);
      ReadDynamic(read, offset, size, wide, little, &pie, &named);
    }
  }
  if (pie || (interpreter && !named)) {
    return GWExecutableRoleProgram;
  }
  return GWExecutableRoleLibrary;
}

GWExecutableRole GWExecutableRoleOfImage(GWExecutableReader read)
{
  static const unsigned char magic[4] = { 0x7f, 'E', 'L', 'F' };
  NSData *head = read(0, 64);
  const unsigned char *b = [head bytes];
  if ([head length] < 52 || memcmp(b, magic, sizeof magic) != 0) {
    return GWExecutableRoleNone;
  }
  BOOL knownClass = b[4] == 1 || b[4] == 2;
  BOOL knownOrder = b[5] == 1 || b[5] == 2;
  if (!knownClass || !knownOrder) {
    return GWExecutableRoleNone;
  }
  BOOL wide = b[4] == 2;
  BOOL little = b[5] == 1;
  if (wide && [head length] < 64) {
    return GWExecutableRoleNone;
  }
  switch (Number(head, 16, 2, little)) {
    case TypeRelocatable:
      return GWExecutableRoleObject;
    case TypeExecutable:
      return GWExecutableRoleProgram;
    case TypeShared:
      return RoleOfSharedObject(read, head, wide, little);
    case TypeCore:
      return GWExecutableRoleCoreDump;
    default:
      return GWExecutableRoleNone;
  }
}

GWExecutableRole GWExecutableRoleOfFile(NSString *path)
{
  /* Not blocking: a FIFO put where a file was must not hold the caller. */
  int fd = open([path fileSystemRepresentation], O_RDONLY | O_NONBLOCK);
  if (fd < 0) {
    return GWExecutableRoleNone;
  }
  struct stat info;
  GWExecutableRole role = GWExecutableRoleNone;
  if (fstat(fd, &info) == 0 && S_ISREG(info.st_mode)) {
    role = GWExecutableRoleOfImage(^NSData *(unsigned long long offset, NSUInteger length) {
      NSMutableData *data = [NSMutableData dataWithLength:length];
      ssize_t got = pread(fd, [data mutableBytes], length, (off_t)offset);
      [data setLength:got > 0 ? (NSUInteger)got : 0];
      return data;
    });
  }
  close(fd);
  return role;
}

/* Whether name[from...] is one or more runs of digits, each after a period. */
static BOOL IsVersionTail(NSString *name, NSUInteger from)
{
  NSUInteger length = [name length];
  BOOL digit = NO;
  for (NSUInteger i = from; i < length; i++) {
    unichar c = [name characterAtIndex:i];
    if (c == '.') {
      if (!digit && i > from) {
        return NO;
      }
      digit = NO;
    }
    else if (c >= '0' && c <= '9' && i > from) {
      digit = YES;
    }
    else {
      return NO;
    }
  }
  return digit;
}

GWExecutableRole GWExecutableRoleLikelyOfName(NSString *name)
{
  NSUInteger length = [name length];
  if ([name hasSuffix:@".so"]) {
    return GWExecutableRoleLibrary;
  }
  NSRange library = [name rangeOfString:@".so." options:NSBackwardsSearch];
  if (library.location != NSNotFound && library.location > 0 &&
      IsVersionTail(name, library.location + 3)) {
    return GWExecutableRoleLibrary;
  }
  if (length > 2 && [name hasSuffix:@".o"]) {
    return GWExecutableRoleObject;
  }
  if ([name isEqualToString:@"core"] || ([name hasPrefix:@"core."] && IsVersionTail(name, 4))) {
    return GWExecutableRoleCoreDump;
  }
  return GWExecutableRoleNone;
}

NSString *GWExecutableRoleKind(GWExecutableRole role)
{
  switch (role) {
    case GWExecutableRoleProgram:
      return GWLocalizedNoop(@"Executable", @"kind of a file");
    case GWExecutableRoleLibrary:
      return GWLocalizedNoop(@"Shared Library", @"kind of a file");
    case GWExecutableRoleObject:
      return GWLocalizedNoop(@"Object File", @"kind of a file");
    case GWExecutableRoleCoreDump:
      return GWLocalizedNoop(@"Core Dump", @"kind of a file");
    case GWExecutableRoleNone:
      break;
  }
  return nil;
}

#pragma mark - Opening

GWExecutableOpening GWDecideExecutableOpening(GWExecutableFacts facts)
{
  switch (facts.role) {
    case GWExecutableRoleNone:
      return GWExecutableOpeningAsDocument;
    case GWExecutableRoleLibrary:
    case GWExecutableRoleObject:
    case GWExecutableRoleCoreDump:
      /* Never run, whatever the bits say: an application that claims it
       * (a debugger for a core dump) may open it, nothing else. */
      return facts.claimed ? GWExecutableOpeningInApplication : GWExecutableOpeningNotAProgram;
    case GWExecutableRoleProgram:
      break;
  }
  /* Marking a program that cannot run here would only lead to a start
   * that fails; it is refused as any foreign program is (S-SHELL-111). */
  if (facts.foreign) {
    return GWExecutableOpeningRefuseForeign;
  }
  if (facts.runnable) {
    return GWExecutableOpeningRun;
  }
  if (facts.owned && !facts.ownerMarked) {
    return facts.readOnlyVolume ? GWExecutableOpeningReadOnly : GWExecutableOpeningAskToMark;
  }
  if (!facts.owned && !facts.anyMarked) {
    return GWExecutableOpeningNotOwner;
  }
  /* It carries a bit, yet the system says no: the bit is not the user's,
   * or the volume does not allow programs.  Another bit would not help. */
  return GWExecutableOpeningNotAllowed;
}

GWExecutableFacts GWExecutableFactsOfFile(NSString *path, GWExecutableRole role)
{
  GWExecutableFacts facts;
  memset(&facts, 0, sizeof facts);
  facts.role = role;
  const char *file = [path fileSystemRepresentation];
  struct stat info;
  if (stat(file, &info) != 0) {
    return facts;
  }
  uid_t user = geteuid();
  /* The administrator may run a file that has any bit, and change any. */
  facts.owned = user == 0 || info.st_uid == user;
  facts.anyMarked = (info.st_mode & (S_IXUSR | S_IXGRP | S_IXOTH)) != 0;
  facts.ownerMarked = user == 0 ? facts.anyMarked : (info.st_mode & S_IXUSR) != 0;
  facts.runnable = access(file, X_OK) == 0;
  struct statvfs volume;
  facts.readOnlyVolume = statvfs(file, &volume) == 0 && (volume.f_flag & ST_RDONLY) != 0;
  return facts;
}

BOOL GWMarkOwnerExecutable(NSString *path, NSString **error)
{
  const char *file = [path fileSystemRepresentation];
  struct stat info;
  /* The mode is read again right before the change, so only the owner's
   * bit is added to what the file has now. */
  if (stat(file, &info) != 0 || chmod(file, (info.st_mode & 07777) | S_IXUSR) != 0) {
    if (error != NULL) {
      *error = [NSString stringWithUTF8String:strerror(errno)];
    }
    return NO;
  }
  return YES;
}

NSString *const GWMarkExecutableButton = GWLocalizedNoop(@"Mark as Executable and Open", @"button");

static NSString *RolePhrase(GWExecutableRole role)
{
  switch (role) {
    case GWExecutableRoleLibrary:
      return @"a shared library";
    case GWExecutableRoleObject:
      return @"an object file";
    case GWExecutableRoleCoreDump:
      return @"a core dump";
    case GWExecutableRoleProgram:
    case GWExecutableRoleNone:
      break;
  }
  return @"a program";
}

NSString *GWExecutableOpeningMessage(GWExecutableOpening opening, NSString *name,
                                     GWExecutableRole role)
{
  NSString *unmarked = [NSString stringWithFormat:@"\"%@\" is a program, but it cannot be opened "
                                                  @"because it is not marked as executable",
                                                  name];
  switch (opening) {
    case GWExecutableOpeningAskToMark:
      return [unmarked stringByAppendingString:@".\n\nDo you want to mark it as executable for its "
                                               @"owner and open it? Only open programs that come "
                                               @"from a source you trust."];
    case GWExecutableOpeningNotOwner:
      return [unmarked stringByAppendingString:@", and only its owner can change that."];
    case GWExecutableOpeningReadOnly:
      return [unmarked stringByAppendingString:@", and the volume it is on is read-only."];
    case GWExecutableOpeningNotAllowed:
      return [NSString stringWithFormat:@"\"%@\" is a program, but you are not allowed to run it, "
                                        @"or the volume it is on does not allow programs to run.",
                                        name];
    case GWExecutableOpeningNotAProgram:
      return [NSString stringWithFormat:@"\"%@\" is %@, not a program, and cannot be opened.", name,
                                        RolePhrase(role)];
    case GWExecutableOpeningAsDocument:
    case GWExecutableOpeningRun:
    case GWExecutableOpeningRefuseForeign:
    case GWExecutableOpeningInApplication:
      break;
  }
  return nil;
}

NSString *GWMarkExecutableFailedMessage(NSString *name, NSString *error)
{
  return [NSString stringWithFormat:@"\"%@\" could not be marked as executable: %@.", name, error];
}
