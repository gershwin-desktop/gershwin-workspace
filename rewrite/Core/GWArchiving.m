/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWArchiving.h"
#import "GWClassicFile.h"
#import "GWLocalization.h"

/* Extensions of archives that hold items.  The compressed forms of tar
 * are named whole below, since "gz" alone is one compressed file. */
static NSSet *ArchiveExtensions(void)
{
  static NSSet *extensions;
  if (extensions == nil) {
    extensions = [[NSSet alloc] initWithObjects:@"7z", @"ar", @"cab", @"cbz", @"cpio", @"iso",
                                                @"rar", @"tar", @"tbz", @"tbz2", @"tgz", @"tlz",
                                                @"txz", @"tzst", @"xar", @"zip", nil];
  }
  return extensions;
}

/* Compressed file extension -> its tool. */
static NSDictionary *Decompressors(void)
{
  static NSDictionary *tools;
  if (tools == nil) {
    tools =
        [[NSDictionary alloc] initWithObjectsAndKeys:@"gzip", @"gz", @"bzip2", @"bz2", @"xz", @"xz",
                                                     @"xz", @"lzma", @"zstd", @"zst", nil];
  }
  return tools;
}

static NSString *Extension(NSString *name)
{
  /* A name that is only an extension (".zip") has none. */
  if ([[name stringByDeletingPathExtension] length] == 0) {
    return @"";
  }
  return [[name pathExtension] lowercaseString];
}

GWArchiveKind GWArchiveKindOfPath(NSString *path)
{
  NSString *name = [path lastPathComponent];
  NSString *extension = Extension(name);
  if ([ArchiveExtensions() containsObject:extension]) {
    return GWArchiveKindArchive;
  }
  if ([Decompressors() objectForKey:extension] != nil) {
    /* "a.tar.gz" is a tar archive, "a.txt.gz" one file. */
    NSString *inner = Extension([name stringByDeletingPathExtension]);
    return [inner isEqualToString:@"tar"] ? GWArchiveKindArchive : GWArchiveKindCompressedFile;
  }
  if (GWIsClassicArchive(path)) {
    return GWArchiveKindClassic;
  }
  return GWArchiveKindNone;
}

BOOL GWIsArchivePath(NSString *path)
{
  return GWArchiveKindOfPath(path) != GWArchiveKindNone;
}

NSString *GWArchiveFolderName(NSString *path)
{
  NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
  /* "Game.sit.hqx" is Game. */
  if ([Extension(name) isEqualToString:@"tar"] ||
      (GWIsClassicEncoding(path) && [@[ @"sit", @"cpt", @"sea" ] containsObject:Extension(name)])) {
    name = [name stringByDeletingPathExtension];
  }
  return name;
}

NSString *GWArchiveNameForItems(NSArray *names)
{
  NSString *base = [names count] == 1
                       ? [[names firstObject] lastPathComponent]
                       : GWLocalized(@"Archive", @"name of an archive of several items");
  return [base stringByAppendingString:@".zip"];
}

NSString *GWArchiveFreeName(NSString *name, BOOL isFolder, BOOL (^taken)(NSString *candidate))
{
  NSString *base = name;
  NSString *extension = @"";
  if (!isFolder && [Extension(name) length] > 0) {
    base = [name stringByDeletingPathExtension];
    extension = [@"." stringByAppendingString:[name pathExtension]];
  }
  NSString *candidate = name;
  for (unsigned long n = 2; taken != nil && taken(candidate); n++) {
    candidate = [NSString stringWithFormat:@"%@ %lu%@", base, n, extension];
  }
  return candidate;
}

BOOL GWArchiveMemberIsSafe(NSString *member)
{
  if ([member length] == 0 || [member hasPrefix:@"/"]) {
    return NO;
  }
  for (NSString *component in [member componentsSeparatedByString:@"/"]) {
    if ([component isEqualToString:@".."]) {
      return NO;
    }
  }
  return YES;
}

NSString *GWArchiveToolPath(NSString *name, NSArray *folders)
{
  if (folders == nil) {
    NSString *search = [[[NSProcessInfo processInfo] environment] objectForKey:@"PATH"];
    folders = [[search ?: @"" componentsSeparatedByString:@":"]
        arrayByAddingObjectsFromArray:@[ @"/usr/local/bin", @"/usr/bin", @"/bin" ]];
  }
  NSFileManager *files = [NSFileManager defaultManager];
  for (NSString *folder in folders) {
    if ([folder length] == 0) {
      continue;
    }
    NSString *path = [folder stringByAppendingPathComponent:name];
    BOOL isFolder = NO;
    if ([files fileExistsAtPath:path isDirectory:&isFolder] && !isFolder &&
        [files isExecutableFileAtPath:path]) {
      return path;
    }
  }
  return nil;
}

NSArray *GWArchiveDistributionCommand(NSString *tool, NSArray *arguments, NSArray *folders)
{
  NSFileManager *files = [NSFileManager defaultManager];
  if (folders == nil) {
    NSMutableArray *found = [NSMutableArray arrayWithObject:@"/usr/lib"];
    for (NSString *name in [files contentsOfDirectoryAtPath:@"/usr/lib" error:NULL]) {
      if ([name rangeOfString:@"-linux-"].location != NSNotFound) {
        [found addObject:[@"/usr/lib" stringByAppendingPathComponent:name]];
      }
    }
    folders = found;
  }
  NSMutableArray *command = [NSMutableArray arrayWithObject:tool];
  if ([tool hasPrefix:@"/usr/bin/"]) {
    for (NSString *folder in folders) {
      NSArray *libraries = [files contentsOfDirectoryAtPath:folder error:NULL];
      if ([[libraries
              filteredArrayUsingPredicate:
                  [NSPredicate predicateWithFormat:@"SELF BEGINSWITH 'libgnustep-base.so.'"]]
              count] > 0) {
        command = [NSMutableArray
            arrayWithObjects:@"/usr/bin/env", [@"LD_LIBRARY_PATH=" stringByAppendingString:folder],
                             @"LD_PRELOAD=", tool, nil];
        break;
      }
    }
  }
  [command addObjectsFromArray:arguments];
  return command;
}

NSString *GWArchiveDecompressorName(NSString *path)
{
  if (GWArchiveKindOfPath(path) != GWArchiveKindCompressedFile) {
    return nil;
  }
  return [Decompressors() objectForKey:Extension([path lastPathComponent])];
}

NSArray *GWArchiveCompressArguments(NSString *output, NSString *metadata)
{
  NSArray *arguments = @[ @"--format", @"zip", @"--null", @"-n", @"-T", @"-", @"-cvf", output ];
  /* "@archive" adds that archive's members; the list read with -T cannot
   * change the folder in NUL mode, so the companions come this way. */
  return metadata != nil ? [arguments arrayByAddingObject:[@"@" stringByAppendingString:metadata]]
                         : arguments;
}

NSString *GWArchiveCompanionMember(NSString *relative)
{
  NSString *folder = [relative stringByDeletingLastPathComponent];
  NSString *name = [@"._" stringByAppendingString:[relative lastPathComponent]];
  return [[@"__MACOSX" stringByAppendingPathComponent:folder] stringByAppendingPathComponent:name];
}

NSArray *GWArchiveListArguments(NSString *archive)
{
  return @[ @"-tvf", archive ];
}

NSArray *GWArchiveExtractArguments(NSString *archive, NSString *folder)
{
  /* bsdtar refuses members with ".." and writes absolute ones below
   * folder; the listing is checked before as well (S-OPS-704). */
  return @[ @"-xvf", archive, @"-C", folder ];
}

NSArray *GWArchiveDecompressArguments(NSString *path)
{
  return @[ @"-dc", path ];
}

NSDictionary *GWArchiveToolEnvironment(void)
{
  NSMutableDictionary *environment =
      [[[NSProcessInfo processInfo] environment] mutableCopy] ?: [NSMutableDictionary dictionary];
  [environment setObject:@"C" forKey:@"LC_ALL"];
  return environment;
}

NSArray *GWArchiveTakeProgressLines(NSMutableString *pending, NSString *chunk, unichar marker,
                                    NSMutableString *errors)
{
  [pending appendString:chunk ?: @""];
  NSMutableArray *names = [NSMutableArray array];
  NSString *prefix = [NSString stringWithFormat:@"%C ", marker];
  for (;;) {
    NSRange end = [pending rangeOfString:@"\n"];
    if (end.location == NSNotFound) {
      break;
    }
    NSString *line = [pending substringToIndex:end.location];
    [pending deleteCharactersInRange:NSMakeRange(0, end.location + 1)];
    if ([line hasPrefix:prefix] && [line rangeOfString:@": "].location == NSNotFound) {
      [names addObject:[line substringFromIndex:2]];
    }
    else if ([line length] > 0) {
      [errors appendFormat:@"%@\n", line];
    }
  }
  return names;
}

BOOL GWArchiveParseListLine(NSString *line, NSString **name, unsigned long long *size)
{
  /* mode, links, owner, group, size, month, day, time or year, name; in
   * the C locale owners and dates have no spaces, a name may. */
  NSScanner *scanner = [NSScanner scannerWithString:line];
  [scanner setCharactersToBeSkipped:nil];
  NSCharacterSet *blanks = [NSCharacterSet characterSetWithCharactersInString:@" \t"];
  NSString *fields[8];
  for (int i = 0; i < 8; i++) {
    [scanner scanCharactersFromSet:blanks intoString:NULL];
    NSString *field = nil;
    if (![scanner scanUpToCharactersFromSet:blanks intoString:&field]) {
      return NO;
    }
    fields[i] = field;
  }
  NSString *mode = fields[0];
  if ([mode length] != 10 ||
      [@"-dlbcpsh" rangeOfString:[mode substringToIndex:1]].location == NSNotFound) {
    return NO;
  }
  NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
  if ([[fields[4] stringByTrimmingCharactersInSet:digits] length] > 0) {
    return NO;
  }
  if ([scanner isAtEnd]) {
    return NO;
  }
  /* One blank separates the date from the name. */
  NSString *rest = [[scanner string] substringFromIndex:[scanner scanLocation] + 1];
  if ([mode hasPrefix:@"l"]) {
    NSRange arrow = [rest rangeOfString:@" -> "];
    if (arrow.location != NSNotFound) {
      rest = [rest substringToIndex:arrow.location];
    }
  }
  else if ([mode hasPrefix:@"h"] || [rest rangeOfString:@" link to "].location != NSNotFound) {
    NSRange link = [rest rangeOfString:@" link to "];
    if (link.location != NSNotFound) {
      rest = [rest substringToIndex:link.location];
    }
  }
  if (name != NULL) {
    *name = rest;
  }
  if (size != NULL) {
    *size = strtoull([fields[4] UTF8String], NULL, 10);
  }
  return [rest length] > 0;
}

NSString *GWArchiveFailureReason(NSString *toolOutput)
{
  NSString *lower = [toolOutput lowercaseString];
  if ([lower rangeOfString:@"passphrase"].location != NSNotFound ||
      [lower rangeOfString:@"encrypt"].location != NSNotFound) {
    return GWLocalized(@"The archive is protected by a password, which is not supported.",
                       @"alert");
  }
  /* The tool's first words of its own, without its name. */
  for (NSString *raw in [toolOutput componentsSeparatedByString:@"\n"]) {
    NSString *line = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([line hasPrefix:@"bsdtar: "]) {
      line = [line substringFromIndex:8];
    }
    if ([line length] == 0 || [line hasPrefix:@"Error exit delayed"]) {
      continue;
    }
    return line;
  }
  return GWLocalized(@"The archive may be damaged, or in a format that cannot be read.", @"alert");
}
