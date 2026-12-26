/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWMissingLibraries.h"

/* A name the loader could have looked for: a file name of a shared
 * library, which never names a folder and is never mistaken for an option
 * by the query programs. */
static BOOL IsLibraryName(NSString *name)
{
  return [name length] > 0 && [name rangeOfString:@"/"].location == NSNotFound &&
         ![name hasPrefix:@"-"] && [name rangeOfString:@".so"].location != NSNotFound;
}

/* The text between start and end in line, when line has both in that
 * order; nil otherwise. */
static NSString *Between(NSString *line, NSString *start, NSString *end)
{
  NSRange first = [line rangeOfString:start];
  if (first.location == NSNotFound) {
    return nil;
  }
  NSUInteger from = NSMaxRange(first);
  NSRange last = [line rangeOfString:end options:0 range:NSMakeRange(from, [line length] - from)];
  if (last.location == NSNotFound) {
    return nil;
  }
  return [line substringWithRange:NSMakeRange(from, last.location - from)];
}

/* The library one line of a loader names as not found, else nil.  Each
 * loader words it its own way; only the wording of "not there" counts, not
 * that of a library that is there but cannot be used. */
static NSString *MissingLibraryInLine(NSString *line)
{
  NSString *name =
      Between(line, @"error while loading shared libraries: ", @": cannot open shared object file");
  if (name == nil) {
    name = Between(line, @"Error loading shared library ", @": No such file or directory");
  }
  if (name == nil) {
    name = Between(line, @"Shared object \"", @"\" not found");
  }
  if (name == nil) {
    name = Between(line, @"can't load library '", @"'");
  }
  return IsLibraryName(name) ? name : nil;
}

NSArray *GWMissingLibrariesInLoaderOutput(NSString *output)
{
  NSMutableArray *libraries = [NSMutableArray array];
  for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
    NSString *name = MissingLibraryInLine(line);
    if (name != nil && ![libraries containsObject:name]) {
      [libraries addObject:name];
    }
  }
  return libraries;
}

GWPackageSystem GWPackageSystemCurrent(void)
{
#if defined(__FreeBSD__)
  return GWPackageSystemFreeBSD;
#elif defined(__OpenBSD__)
  return GWPackageSystemOpenBSD;
#elif defined(__linux__)
  NSFileManager *files = [NSFileManager defaultManager];
  if ([files fileExistsAtPath:@"/etc/debian_version"]) {
    return GWPackageSystemDebian;
  }
  if ([files fileExistsAtPath:@"/etc/arch-release"]) {
    return GWPackageSystemArch;
  }
  return GWPackageSystemNone;
#else
  return GWPackageSystemNone;
#endif
}

/* The library's name as a regular expression that matches nothing else. */
static NSString *Literal(NSString *name)
{
  NSMutableString *pattern = [NSMutableString string];
  NSCharacterSet *special = [NSCharacterSet characterSetWithCharactersInString:@".+*?()[]{}|^$\\"];
  for (NSUInteger i = 0; i < [name length]; i++) {
    unichar c = [name characterAtIndex:i];
    if ([special characterIsMember:c]) {
      [pattern appendString:@"\\"];
    }
    [pattern appendFormat:@"%C", c];
  }
  return pattern;
}

/* OpenBSD's libraries are named libX.so.MAJOR.MINOR, and any minor version
 * of the major one the program wants serves it. */
static NSString *OpenBSDMajor(NSString *name)
{
  NSRange so = [name rangeOfString:@".so."];
  if (so.location == NSNotFound) {
    return name;
  }
  NSString *versions = [name substringFromIndex:NSMaxRange(so)];
  NSString *major = [[versions componentsSeparatedByString:@"."] firstObject];
  return [NSString stringWithFormat:@"%@%@.", [name substringToIndex:NSMaxRange(so)], major];
}

NSArray *GWProviderQuery(NSString *library, GWPackageSystem system)
{
  if (!IsLibraryName(library)) {
    return nil;
  }
  NSString *file = [@"/" stringByAppendingString:Literal(library)];
  switch (system) {
    case GWPackageSystemDebian:
      return @[ @"apt-file", @"search", @"-l", @"-x", [file stringByAppendingString:@"$"] ];
    case GWPackageSystemArch:
      return @[ @"pacman", @"-Fq", library ];
    case GWPackageSystemFreeBSD:
      return @[ @"pkg", @"provides", [file stringByAppendingString:@"$"] ];
    case GWPackageSystemOpenBSD:
      return @[ @"pkg_locate", [@"/" stringByAppendingString:OpenBSDMajor(library)] ];
    case GWPackageSystemNone:
      break;
  }
  return nil;
}

NSArray *GWProgramProviderQuery(NSString *program, GWPackageSystem system)
{
  if ([program length] == 0 || [program rangeOfString:@"/"].location != NSNotFound ||
      [program hasPrefix:@"-"]) {
    return nil;
  }
  NSString *file = [@"/s?bin/" stringByAppendingString:Literal(program)];
  switch (system) {
    case GWPackageSystemDebian:
      return @[ @"apt-file", @"search", @"-l", @"-x", [file stringByAppendingString:@"$"] ];
    case GWPackageSystemArch:
      return @[ @"pacman", @"-Fq", [@"/usr/bin/" stringByAppendingString:program] ];
    case GWPackageSystemFreeBSD:
      return @[ @"pkg", @"provides", [file stringByAppendingString:@"$"] ];
    case GWPackageSystemOpenBSD:
      return @[ @"pkg_locate", [@"/bin/" stringByAppendingString:program] ];
    case GWPackageSystemNone:
      break;
  }
  return nil;
}

/* A package name of the form NAME-VERSION without the version: the part
 * before the last hyphen that is followed by a digit. */
static NSString *WithoutVersion(NSString *name)
{
  for (NSUInteger i = [name length]; i > 1; i--) {
    unichar c = [name characterAtIndex:i - 1];
    if (c == '-' && i < [name length] &&
        [[NSCharacterSet decimalDigitCharacterSet] characterIsMember:[name characterAtIndex:i]]) {
      return [name substringToIndex:i - 1];
    }
  }
  return name;
}

/* OpenBSD's stem: the name up to the first hyphen that starts the version. */
static NSString *Stem(NSString *name)
{
  NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
  for (NSUInteger i = 1; i + 1 < [name length]; i++) {
    if ([name characterAtIndex:i] == '-' &&
        [digits characterIsMember:[name characterAtIndex:i + 1]]) {
      return [name substringToIndex:i];
    }
  }
  return name;
}

/* The package one line of the query's output names, else nil. */
static NSString *ProviderInLine(NSString *line, GWPackageSystem system)
{
  NSString *text =
      [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([text length] == 0) {
    return nil;
  }
  NSString *name = nil;
  switch (system) {
    case GWPackageSystemDebian:
      /* One package name a line; anything else is a message. */
      name = [text rangeOfCharacterFromSet:[NSCharacterSet whitespaceCharacterSet]].location ==
                     NSNotFound
                 ? text
                 : nil;
      break;
    case GWPackageSystemArch:
      name = [[text componentsSeparatedByString:@"/"] lastObject];
      name = [text rangeOfString:@"/"].location != NSNotFound ? name : nil;
      break;
    case GWPackageSystemFreeBSD:
      if ([text hasPrefix:@"Name"] && [text rangeOfString:@":"].location != NSNotFound) {
        NSString *value = [text substringFromIndex:NSMaxRange([text rangeOfString:@":"])];
        name = WithoutVersion(
            [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]);
      }
      break;
    case GWPackageSystemOpenBSD:
      if ([text rangeOfString:@":"].location != NSNotFound) {
        name = Stem([[text componentsSeparatedByString:@":"] firstObject]);
      }
      break;
    case GWPackageSystemNone:
      break;
  }
  return [name length] > 0 ? name : nil;
}

NSArray *GWProvidersInQueryOutput(NSString *output, GWPackageSystem system)
{
  NSMutableArray *packages = [NSMutableArray array];
  for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
    NSString *name = ProviderInLine(line, system);
    if (name != nil && ![packages containsObject:name]) {
      [packages addObject:name];
    }
  }
  return packages;
}

NSArray *GWPackagesOfRequest(NSDictionary *request)
{
  id list = [request isKindOfClass:[NSDictionary class]] ? [request objectForKey:@"packages"] : nil;
  if (![list isKindOfClass:[NSArray class]]) {
    return @[];
  }
  NSMutableArray *packages = [NSMutableArray array];
  for (id name in list) {
    if ([name isKindOfClass:[NSString class]] && [name length] > 0 &&
        ![packages containsObject:name]) {
      [packages addObject:name];
    }
  }
  return packages;
}

NSDictionary *GWPackageRequest(NSDictionary *dependencies, NSArray *packages)
{
  NSMutableDictionary *request = [NSMutableDictionary dictionary];
  if ([dependencies isKindOfClass:[NSDictionary class]]) {
    [request addEntriesFromDictionary:dependencies];
  }
  NSMutableArray *all = [GWPackagesOfRequest(request) mutableCopy];
  for (NSString *name in packages) {
    if (![all containsObject:name]) {
      [all addObject:name];
    }
  }
  [request setObject:all forKey:@"packages"];
  return request;
}

NSString *GWPackageRequestPath(NSString *directory, NSString *name)
{
  NSString *safe = [name stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
  return [directory stringByAppendingPathComponent:[safe stringByAppendingPathExtension:@"plist"]];
}

NSString *GWApplicationBundleOfProgram(NSString *path)
{
  NSString *folder = [path stringByDeletingLastPathComponent];
  while ([folder length] > 1) {
    if ([[folder pathExtension] isEqualToString:@"app"]) {
      return folder;
    }
    folder = [folder stringByDeletingLastPathComponent];
  }
  return nil;
}
