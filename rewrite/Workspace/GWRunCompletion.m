/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWRunCompletion.h"

#import <GWPlatform/GWShellPaths.h>

#include <unistd.h>

const NSTimeInterval GWListingCacheLifetime = 10;

NSArray *GWRunCommandWords(NSString *line)
{
  NSMutableArray *words = [NSMutableArray array];
  NSMutableString *word = nil;
  BOOL quoted = NO;
  for (NSUInteger i = 0; i < [line length]; i++) {
    unichar c = [line characterAtIndex:i];
    if (c == '"') {
      quoted = !quoted;
      /* "" is an empty word, not nothing. */
      word = word ?: [NSMutableString string];
    }
    else if (!quoted && (c == ' ' || c == '\t')) {
      if (word != nil) {
        [words addObject:[word copy]];
        word = nil;
      }
    }
    else {
      word = word ?: [NSMutableString string];
      [word appendFormat:@"%C", c];
    }
  }
  if (word != nil) {
    [words addObject:[word copy]];
  }
  return (quoted || [words count] == 0) ? nil : words;
}

static BOOL IsExecutableFile(NSString *path)
{
  BOOL directory = NO;
  return [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&directory] &&
         !directory && access([path fileSystemRepresentation], X_OK) == 0;
}

NSArray *GWRunPathFolders(void)
{
  NSString *path = [[[NSProcessInfo processInfo] environment] objectForKey:@"PATH"];
  NSMutableArray *folders = [NSMutableArray array];
  for (NSString *folder in [path componentsSeparatedByString:@":"]) {
    if ([folder length] > 0) {
      [folders addObject:folder];
    }
  }
  return folders;
}

NSArray *GWRunApplicationFolders(void)
{
  return NSSearchPathForDirectoriesInDomains(NSApplicationDirectory, NSAllDomainsMask, YES);
}

NSString *GWRunCommandExecutable(NSString *word)
{
  if ([word length] == 0) {
    return nil;
  }
  if ([word rangeOfString:@"/"].location != NSNotFound) {
    return IsExecutableFile(word) ? word : nil;
  }
  for (NSString *folder in GWRunPathFolders()) {
    NSString *candidate = [folder stringByAppendingPathComponent:word];
    if (IsExecutableFile(candidate)) {
      return candidate;
    }
  }
  return nil;
}

#pragma mark - Listing cache

@implementation GWListingCache {
  NSTimeInterval (^_clock)(void);
  NSMutableDictionary *_listings; /* path -> @[ time, names ] */
}

- (instancetype)initWithClock:(NSTimeInterval (^)(void))clock
{
  self = [super init];
  if (self != nil) {
    _clock = [clock copy];
    _listings = [NSMutableDictionary dictionary];
  }
  return self;
}

- (NSArray *)namesInDirectory:(NSString *)path
{
  NSTimeInterval now = _clock();
  NSArray *entry = [_listings objectForKey:path];
  if (entry != nil && now - [[entry objectAtIndex:0] doubleValue] < GWListingCacheLifetime) {
    return [entry objectAtIndex:1];
  }
  NSArray *names = [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:path error:NULL]
      sortedArrayUsingSelector:@selector(compare:)];
  names = names ?: @[];
  [_listings setObject:@[ @(now), names ] forKey:path];
  return names;
}

@end

#pragma mark - Completion

/* The first name in name order, across the folders, that extends prefix.
 * Bundles are named without ".app" when stripApp is YES.  Names starting
 * with a dot only for a prefix that does.  Answers the rest of the name. */
static NSString *FirstNameExtending(NSString *prefix, NSArray *folders, GWListingCache *cache,
                                    BOOL stripApp, BOOL executablesOnly)
{
  BOOL hidden = [prefix hasPrefix:@"."];
  NSMutableArray *candidates = [NSMutableArray array];
  for (NSString *folder in folders) {
    for (NSString *name in [cache namesInDirectory:folder]) {
      NSString *shown = stripApp && [[name pathExtension] isEqualToString:@"app"]
                            ? [name stringByDeletingPathExtension]
                            : name;
      if ([shown hasPrefix:prefix] && [shown length] > [prefix length] &&
          (hidden || ![shown hasPrefix:@"."]) &&
          (!executablesOnly || IsExecutableFile([folder stringByAppendingPathComponent:name]))) {
        [candidates addObject:shown];
      }
    }
  }
  return [[[candidates sortedArrayUsingSelector:@selector(compare:)] firstObject]
      substringFromIndex:[prefix length]];
}

NSString *GWRunCompletionSuffix(NSString *typed, BOOL explicitTab, NSArray *applicationFolders,
                                NSArray *pathFolders, GWListingCache *cache)
{
  if ([typed length] == 0 || [typed hasSuffix:@" "] || [typed rangeOfString:@"\""].length > 0) {
    return nil;
  }
  NSString *lastWord = [[typed componentsSeparatedByString:@" "] lastObject];
  if ([lastWord rangeOfString:@"/"].length > 0 || [lastWord hasPrefix:@"~"]) {
    return GWFolderCompletionSuffix(lastWord, nil);
  }
  NSString *rest = FirstNameExtending(typed, applicationFolders, cache, YES, NO);
  if (rest == nil && explicitTab) {
    rest = FirstNameExtending(typed, pathFolders, cache, NO, YES);
  }
  return rest;
}

#pragma mark - Targets

@implementation GWRunTarget
@end

static NSString *ApplicationNamed(NSString *name, NSArray *folders)
{
  for (NSString *folder in folders) {
    NSString *bundle = [folder stringByAppendingPathComponent:[name stringByAppendingString:@".app"]];
    BOOL directory = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath:bundle isDirectory:&directory] &&
        directory) {
      return bundle;
    }
  }
  return nil;
}

static GWRunTarget *TargetOf(GWRunTargetKind kind, NSString *location, NSArray *arguments)
{
  GWRunTarget *target = [[GWRunTarget alloc] init];
  target.kind = kind;
  target.location = location;
  target.arguments = arguments;
  return target;
}

GWRunTarget *GWRunTargetForLine(NSString *line, NSArray *applicationFolders)
{
  NSArray *words = GWRunCommandWords(line);
  if (words == nil) {
    return nil;
  }
  if ([[words firstObject] rangeOfString:@"://"].length > 0) {
    return TargetOf(GWRunTargetURL, [words firstObject], @[]);
  }
  for (NSUInteger count = [words count]; count > 0; count--) {
    NSString *name = [[words subarrayWithRange:NSMakeRange(0, count)] componentsJoinedByString:@" "];
    NSArray *arguments = [words subarrayWithRange:NSMakeRange(count, [words count] - count)];
    NSString *executable = GWRunCommandExecutable(name);
    if (executable != nil) {
      return TargetOf(GWRunTargetExecutable, executable, arguments);
    }
    NSString *application = ApplicationNamed(name, applicationFolders);
    if (application != nil) {
      return TargetOf(GWRunTargetApplication, application, arguments);
    }
  }
  return nil;
}
