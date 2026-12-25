/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLaunchEnvironment.h"
#import "GWLocalization.h"

#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <sys/stat.h>

const NSTimeInterval GWLaunchWatchSeconds = 10.0;

#pragma mark - Environment

NSDictionary *GWScaleVariables(double scale)
{
  if (!(scale > 0)) {
    return @{};
  }
  /* GDK takes whole numbers only; the others take the fraction as it is. */
  long whole = lround(scale);
  if (whole < 1) {
    whole = 1;
  }
  NSString *exact = [NSString stringWithFormat:@"%g", scale];
  return @{
    @"QT_SCALE_FACTOR" : exact,
    @"WINIT_X11_SCALE_FACTOR" : exact,
    @"GDK_SCALE" : [NSString stringWithFormat:@"%ld", whole],
  };
}

static BOOL GroupRequirementsMet(NSDictionary *group, GWPathExists exists)
{
  id
    requires
  = [group objectForKey:@"Requires"];
  if (requires == nil) {
    return YES;
  }
  if (![requires isKindOfClass:[NSArray class]]) {
    return NO;
  }
  for (id path in requires) {
    /* A relative path would be tested against whatever folder Workspace
     * runs in, so it can never be a requirement that is met. */
    if (![path isKindOfClass:[NSString class]] || ![path isAbsolutePath] || !exists(path)) {
      return NO;
    }
  }
  return YES;
}

/* The names and texts under key, without entries of any other shape. */
static NSDictionary *GroupTexts(NSDictionary *group, NSString *key)
{
  NSDictionary *all = [group objectForKey:key];
  if (![all isKindOfClass:[NSDictionary class]]) {
    return @{};
  }
  NSMutableDictionary *texts = [NSMutableDictionary dictionary];
  for (id name in all) {
    id value = [all objectForKey:name];
    if ([name isKindOfClass:[NSString class]] && [value isKindOfClass:[NSString class]]) {
      [texts setObject:value forKey:name];
    }
  }
  return texts;
}

static void AddListItem(NSMutableDictionary *env, NSString *name, NSString *item)
{
  NSString *list = [env objectForKey:name];
  /* The loaders take spaces between preloaded libraries as well as colons,
   * so a library the caller named either way is not named twice. */
  NSString *separators = [name isEqualToString:@"LD_PRELOAD"] ? @": " : @":";
  NSCharacterSet *set = [NSCharacterSet characterSetWithCharactersInString:separators];
  if ([[list stringByTrimmingCharactersInSet:set] length] == 0) {
    [env setObject:item forKey:name];
  }
  else if (![[list componentsSeparatedByCharactersInSet:set] containsObject:item]) {
    [env setObject:[NSString stringWithFormat:@"%@:%@", item, list] forKey:name];
  }
}

NSDictionary *GWLaunchEnvironment(NSDictionary *base, NSArray *table, double scale)
{
  return GWLaunchEnvironmentFor(base, table, scale, NO, nil);
}

NSDictionary *GWLaunchEnvironmentFor(NSDictionary *base, NSArray *table, double scale, BOOL setID,
                                     GWPathExists exists)
{
  NSMutableDictionary *env = [NSMutableDictionary dictionaryWithDictionary:base ?: @{}];
#if defined(_WIN32)
  /* None of the modules or preloads of the table exists on Windows. */
  table = nil;
#endif
  if (exists == nil) {
    exists = ^BOOL(NSString *path) {
      return [[NSFileManager defaultManager] fileExistsAtPath:path];
    };
  }
  /* The scale first, then the table. */
  NSDictionary *scaleVariables = GWScaleVariables(scale);
  for (NSString *name in scaleVariables) {
    if ([env objectForKey:name] == nil) {
      [env setObject:[scaleVariables objectForKey:name] forKey:name];
    }
  }
  for (id group in table) {
    if (![group isKindOfClass:[NSDictionary class]] || !GroupRequirementsMet(group, exists)) {
      continue;
    }
    NSDictionary *lists = GroupTexts(group, @"Lists");
    for (NSString *name in lists) {
      /* The loader of a set-ID program ignores these; leaving them out
       * keeps desktop libraries away from programs with other rights. */
      if (setID && [name hasPrefix:@"LD_"]) {
        continue;
      }
      AddListItem(env, name, [lists objectForKey:name]);
    }
    NSDictionary *variables = GroupTexts(group, @"Variables");
    for (NSString *name in variables) {
      if ([env objectForKey:name] == nil) {
        [env setObject:[variables objectForKey:name] forKey:name];
      }
    }
  }
  return env;
}

BOOL GWProgramIsSetID(NSString *path)
{
#if defined(_WIN32)
  (void)path;
  return NO;
#else
  struct stat info;
  if (path == nil || stat([path fileSystemRepresentation], &info) != 0) {
    return NO;
  }
  return (info.st_mode & (S_ISUID | S_ISGID)) != 0;
#endif
}

#pragma mark - Binaries

GWBinaryHost GWBinaryHostCurrent(void)
{
  GWBinaryHost host;
  host.elfClass = sizeof(void *) == 8 ? 2 : 1;
  {
    const unsigned short probe = 1;
    host.dataOrder = *(const unsigned char *)&probe == 1 ? 1 : 2;
  }
#if defined(__x86_64__)
  host.machine = 62;
#elif defined(__i386__)
  host.machine = 3;
#elif defined(__aarch64__)
  host.machine = 183;
#elif defined(__arm__)
  host.machine = 40;
#elif defined(__riscv)
  host.machine = 243;
#elif defined(__powerpc64__)
  host.machine = 21;
#elif defined(__powerpc__)
  host.machine = 20;
#elif defined(__mips__)
  host.machine = 8;
#elif defined(__s390x__)
  host.machine = 22;
#else
  host.machine = 0;
#endif
#if defined(__linux__)
  host.osABI = 3;
  host.isLinux = YES;
#elif defined(__FreeBSD__)
  host.osABI = 9;
  host.isLinux = NO;
#elif defined(__OpenBSD__)
  host.osABI = 12;
  host.isLinux = NO;
#else
  host.osABI = 0;
  host.isLinux = NO;
#endif
  return host;
}

static unsigned long long ReadNumber(const unsigned char *bytes, NSUInteger length, NSUInteger at,
                                     NSUInteger size, BOOL little)
{
  unsigned long long value = 0;
  if (at > length || size > length - at) {
    return 0;
  }
  for (NSUInteger i = 0; i < size; i++) {
    unsigned long long byte = bytes[at + (little ? size - 1 - i : i)];
    value = (value << 8) | byte;
  }
  return value;
}

/* YES when a PT_NOTE segment holds the GNU ABI tag naming Linux. */
static BOOL HasLinuxABITag(const unsigned char *b, NSUInteger length, BOOL wide, BOOL little)
{
  unsigned long long phoff =
      wide ? ReadNumber(b, length, 32, 8, little) : ReadNumber(b, length, 28, 4, little);
  unsigned long long entry = ReadNumber(b, length, wide ? 54 : 42, 2, little);
  unsigned long long count = ReadNumber(b, length, wide ? 56 : 44, 2, little);
  if (entry < (wide ? 56 : 32) || count > 128) {
    return NO;
  }
  for (unsigned long long i = 0; i < count; i++) {
    unsigned long long at = phoff + i * entry;
    if (at > length || ReadNumber(b, length, (NSUInteger)at, 4, little) != 4) {
      continue;
    }
    unsigned long long offset = wide ? ReadNumber(b, length, (NSUInteger)at + 8, 8, little)
                                     : ReadNumber(b, length, (NSUInteger)at + 4, 4, little);
    unsigned long long size = wide ? ReadNumber(b, length, (NSUInteger)at + 32, 8, little)
                                   : ReadNumber(b, length, (NSUInteger)at + 16, 4, little);
    unsigned long long end = offset + size;
    /* Notes are a header of three words, the name and the description,
     * each padded to four bytes. */
    while (offset + 12 <= end && offset + 12 <= length) {
      unsigned long long nameSize = ReadNumber(b, length, (NSUInteger)offset, 4, little);
      unsigned long long descSize = ReadNumber(b, length, (NSUInteger)offset + 4, 4, little);
      unsigned long long type = ReadNumber(b, length, (NSUInteger)offset + 8, 4, little);
      unsigned long long nameAt = offset + 12;
      unsigned long long descAt = nameAt + ((nameSize + 3) & ~3ULL);
      if (type == 1 && nameSize == 4 && descSize >= 4 && descAt + 4 <= length &&
          memcmp(b + nameAt, "GNU\0", 4) == 0 &&
          ReadNumber(b, length, (NSUInteger)descAt, 4, little) == 0) {
        return YES;
      }
      offset = descAt + ((descSize + 3) & ~3ULL);
    }
  }
  return NO;
}

static NSString *ProcessorName(unsigned short machine)
{
  switch (machine) {
    case 3:
      return @"x86";
    case 8:
      return @"MIPS";
    case 20:
      return @"PowerPC";
    case 21:
      return @"64-bit PowerPC";
    case 22:
      return @"S/390";
    case 40:
      return @"ARM";
    case 62:
      return @"x86-64";
    case 183:
      return @"AArch64";
    case 243:
      return @"RISC-V";
    case 258:
      return @"LoongArch";
    default:
      return [NSString stringWithFormat:@"type %u", (unsigned)machine];
  }
}

GWBinaryKind GWClassifyExecutableHeader(NSData *header, GWBinaryHost host, NSString **what)
{
  const unsigned char *b = [header bytes];
  NSUInteger length = [header length];
  if (length < 20 ||
      memcmp(b,
             "\x7f"
             "ELF",
             4) != 0 ||
      (b[4] != 1 && b[4] != 2) || (b[5] != 1 && b[5] != 2)) {
    return GWBinaryKindOther;
  }
  BOOL wide = b[4] == 2;
  BOOL little = b[5] == 1;
  unsigned char abi = b[7];
  unsigned short machine = (unsigned short)ReadNumber(b, length, 18, 2, little);
  NSString *reason = nil;

  if (b[4] != host.elfClass) {
    reason =
        wide ? GWLocalized(@"a 64-bit program", @"kind of program, in: %@ is %@ and cannot run")
             : GWLocalized(@"a 32-bit program", @"kind of program, in: %@ is %@ and cannot run");
  }
  else if (b[5] != host.dataOrder) {
    reason = little ? GWLocalized(@"a little-endian program",
                                  @"kind of program, in: %@ is %@ and cannot run")
                    : GWLocalized(@"a big-endian program",
                                  @"kind of program, in: %@ is %@ and cannot run");
  }
  else if (host.machine != 0 && machine != host.machine) {
    reason =
        [NSString stringWithFormat:GWLocalized(@"a program for the %@ processor",
                                               @"kind of program, in: %@ is %@ and cannot run"),
                                   ProcessorName(machine)];
  }
  else if (abi == 0) {
    /* The generic ABI is also what Linux programs carry; their note says
     * so, and it matters only where Linux is not the host. */
    if (!host.isLinux && HasLinuxABITag(b, length, wide, little)) {
      reason = GWLocalized(@"a Linux program", @"kind of program, in: %@ is %@ and cannot run");
    }
  }
  else if (abi != host.osABI && !(abi == 3 && host.isLinux)) {
    switch (abi) {
      case 3:
        reason = GWLocalized(@"a Linux program", @"kind of program, in: %@ is %@ and cannot run");
        break;
      case 9:
        reason = GWLocalized(@"a FreeBSD program", @"kind of program, in: %@ is %@ and cannot run");
        break;
      case 12:
        reason =
            GWLocalized(@"an OpenBSD program", @"kind of program, in: %@ is %@ and cannot run");
        break;
      default:
        reason = [NSString
            stringWithFormat:GWLocalized(@"a program for another operating system (ABI %u)",
                                         @"kind of program, in: %@ is %@ and cannot run"),
                             (unsigned)abi];
        break;
    }
  }
  if (reason == nil) {
    return GWBinaryKindNative;
  }
  if (what != NULL) {
    *what = reason;
  }
  return GWBinaryKindForeign;
}

GWBinaryKind GWClassifyExecutableAtPath(NSString *path, NSString **what)
{
  NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
  if (file == nil) {
    return GWBinaryKindOther;
  }
  NSData *head = nil;
  @try {
    head = [file readDataOfLength:8192];
    [file closeFile];
  }
  @catch (NSException *exception) {
    return GWBinaryKindOther;
  }
  return GWClassifyExecutableHeader(head, GWBinaryHostCurrent(), what);
}

#pragma mark - Out-of-memory score

BOOL GWResetOOMScoreFile(NSString *path)
{
  FILE *file = fopen([path fileSystemRepresentation], "w");
  if (file == NULL) {
    return NO;
  }
  BOOL ok = fputs("0\n", file) >= 0;
  return fclose(file) == 0 && ok;
}

BOOL GWResetOOMScore(int pid)
{
#if defined(__linux__)
  NSString *path = [NSString stringWithFormat:@"/proc/%d/oom_score_adj", pid];
  if (GWResetOOMScoreFile(path)) {
    return YES;
  }
  /* A process that ended meanwhile is as released as one can be. */
  return ![[NSFileManager defaultManager] fileExistsAtPath:path];
#else
  (void)pid;
  return YES;
#endif
}

#pragma mark - Stderr and early exits

NSString *GWStderrTail(NSData *captured, NSUInteger maxLines, NSUInteger maxBytes)
{
  const unsigned char *b = [captured bytes];
  NSUInteger length = [captured length];
  if (length == 0 || maxLines == 0 || maxBytes == 0) {
    return nil;
  }
  NSUInteger start = length > maxBytes ? length - maxBytes : 0;
  if (start > 0) {
    /* The cut probably fell inside a line: start at the next line when
     * there is text after it, else keep the end of the one long line. */
    NSUInteger at = start;
    while (at < length && b[at] != '\n') {
      at++;
    }
    if (at + 1 < length && b[at + 1] != '\n') {
      start = at + 1;
    }
    /* Never begin in the middle of a UTF-8 sequence. */
    while (start < length && (b[start] & 0xC0) == 0x80) {
      start++;
    }
  }
  NSData *piece = [NSData dataWithBytes:b + start length:length - start];
  NSString *text = [[NSString alloc] initWithData:piece encoding:NSUTF8StringEncoding];
  if (text == nil) {
    text = [[NSString alloc] initWithData:piece encoding:NSISOLatin1StringEncoding];
  }
  NSMutableArray *lines = [[text componentsSeparatedByString:@"\n"] mutableCopy];
  while ([lines count] > 0 &&
         [[[lines lastObject]
             stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
             length] == 0) {
    [lines removeLastObject];
  }
  if ([lines count] > maxLines) {
    [lines removeObjectsInRange:NSMakeRange(0, [lines count] - maxLines)];
  }
  NSString *result =
      [[lines componentsJoinedByString:@"\n"] stringByReplacingOccurrencesOfString:@"\r"
                                                                        withString:@""];
  return [result length] > 0 ? result : nil;
}

/* Only these signals say the program broke; the others (kill, terminate,
 * interrupt, hang-up, quit) are somebody stopping it on purpose, a user, a
 * script or a session, and are no failure to report. */
static BOOL IsCrashSignal(int signal)
{
  switch (signal) {
    case SIGSEGV:
    case SIGILL:
    case SIGFPE:
    case SIGABRT:
    case SIGTRAP:
#ifdef SIGBUS
    case SIGBUS:
#endif
#ifdef SIGSYS
    case SIGSYS:
#endif
      return YES;
    default:
      return NO;
  }
}

BOOL GWLaunchFailureWanted(NSTimeInterval elapsed, int status, BOOL signalled)
{
  if (elapsed >= GWLaunchWatchSeconds) {
    return NO;
  }
  return signalled ? IsCrashSignal(status) : status != 0;
}

NSString *const GWLaunchCrashTitle = @"Application Error";

NSString *GWLaunchFailureTitle(NSString *name)
{
  return [NSString
      stringWithFormat:GWLocalized(@"%@ could not be opened", @"alert title: name"), name];
}

NSString *GWLaunchFailureMessage(NSString *name, int status, BOOL signalled, NSString *tail)
{
  NSString *how = [NSString
      stringWithFormat:signalled ? GWLocalized(@"The application \"%@\" was ended by signal %d.",
                                               @"alert: name, signal")
                                 : GWLocalized(@"The application \"%@\" exited with status %d.",
                                               @"alert: name, status"),
                       name, status];
  if ([tail length] == 0) {
    return [NSString
        stringWithFormat:@"%@\n\n%@", how, GWLocalized(@"It printed no error message.", @"alert")];
  }
  return [NSString stringWithFormat:@"%@\n\n%@", how, tail];
}

NSString *GWForeignBinaryMessage(NSString *name, NSString *what)
{
  return [NSString stringWithFormat:GWLocalized(@"%@ is %@ and cannot run on this system.",
                                                @"alert: name, what kind of program"),
                                    name, what];
}
