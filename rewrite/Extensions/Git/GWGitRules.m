/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWGitRules.h"

NSString *GWGitFindExecutable(NSString *name, NSString *searchPath)
{
  NSFileManager *files = [NSFileManager defaultManager];
  for (NSString *folder in [searchPath componentsSeparatedByString:@":"]) {
    if ([folder length] == 0) {
      continue;
    }
    NSString *candidate = [folder stringByAppendingPathComponent:name];
    BOOL directory = NO;
    if ([files fileExistsAtPath:candidate isDirectory:&directory] && !directory &&
        [files isExecutableFileAtPath:candidate]) {
      return candidate;
    }
  }
  return nil;
}

NSString *GWGitWorkTreeRoot(NSString *path)
{
  if ([path length] == 0 || ![path isAbsolutePath]) {
    return nil;
  }
  NSString *standard = [path stringByStandardizingPath];
  /* Git's own data is no part of the tree. */
  if ([[standard pathComponents] containsObject:@".git"]) {
    return nil;
  }
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *folder = standard;
  BOOL directory = NO;
  if (!([files fileExistsAtPath:folder isDirectory:&directory] && directory)) {
    folder = [folder stringByDeletingLastPathComponent];
  }
  while ([folder length] > 0) {
    if ([files fileExistsAtPath:[folder stringByAppendingPathComponent:@".git"]]) {
      return folder;
    }
    if ([folder isEqualToString:@"/"]) {
      break;
    }
    folder = [folder stringByDeletingLastPathComponent];
  }
  return nil;
}

NSString *GWGitCommonWorkTree(NSArray *paths)
{
  NSString *common = nil;
  for (NSString *path in paths) {
    NSString *root = GWGitWorkTreeRoot(path);
    if (root == nil || (common != nil && ![common isEqualToString:root])) {
      return nil;
    }
    common = root;
  }
  return common;
}

BOOL GWGitIsWorkTreeRoot(NSString *path)
{
  if ([path length] == 0 || [[path lastPathComponent] isEqualToString:@".git"]) {
    return NO;
  }
  return [[NSFileManager defaultManager]
      fileExistsAtPath:[path stringByAppendingPathComponent:@".git"]];
}

NSArray *GWGitRelativePaths(NSArray *paths, NSString *root)
{
  NSMutableArray *relative = [NSMutableArray array];
  NSString *top = [root stringByStandardizingPath];
  NSString *prefix = [top hasSuffix:@"/"] ? top : [top stringByAppendingString:@"/"];
  for (NSString *path in paths) {
    NSString *standard = [path stringByStandardizingPath];
    if ([standard isEqualToString:top]) {
      [relative addObject:@"."];
    }
    else if ([standard hasPrefix:prefix]) {
      [relative addObject:[standard substringFromIndex:[prefix length]]];
    }
  }
  return relative;
}

NSArray *GWGitArguments(GWGitCommand command, NSArray *relativePaths, NSString *message)
{
  NSMutableArray *arguments = [NSMutableArray array];
  BOOL withPaths = YES;
  switch (command) {
    case GWGitCommandStatus:
      [arguments addObject:@"status"];
      break;
    case GWGitCommandLog:
      [arguments addObjectsFromArray:@[
        @"log", @"--no-color", @"--max-count=200", @"--date=short", @"--format=%h  %ad  %an  %s"
      ]];
      break;
    case GWGitCommandDiff:
      [arguments addObjectsFromArray:@[ @"diff", @"--no-color" ]];
      break;
    case GWGitCommandAdd:
      [arguments addObject:@"add"];
      break;
    case GWGitCommandDiscard:
      [arguments addObject:@"checkout"];
      break;
    case GWGitCommandCommit: {
      NSString *trimmed = [message
          stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
      if ([trimmed length] == 0) {
        return nil;
      }
      /* What is staged, as git commit does; Add stages the selection. */
      [arguments addObjectsFromArray:@[ @"commit", @"-m", message ]];
      withPaths = NO;
      break;
    }
    case GWGitCommandPull:
      [arguments addObjectsFromArray:@[ @"pull", @"--ff-only" ]];
      withPaths = NO;
      break;
    case GWGitCommandPush:
      [arguments addObject:@"push"];
      withPaths = NO;
      break;
    case GWGitCommandCount:
      [arguments addObjectsFromArray:@[ @"status", @"--porcelain=v1", @"-z" ]];
      withPaths = NO;
      break;
  }
  if (withPaths && [relativePaths count] > 0) {
    /* "--" keeps a file named like an option a file. */
    [arguments addObject:@"--"];
    [arguments addObjectsFromArray:relativePaths];
  }
  return arguments;
}

NSString *GWGitCommandTitle(GWGitCommand command)
{
  switch (command) {
    case GWGitCommandStatus:
      return @"Status";
    case GWGitCommandLog:
      return @"Log";
    case GWGitCommandDiff:
      return @"Diff";
    case GWGitCommandAdd:
      return @"Add";
    case GWGitCommandDiscard:
      return @"Discard Changes...";
    case GWGitCommandCommit:
      return @"Commit...";
    case GWGitCommandPull:
      return @"Pull";
    case GWGitCommandPush:
      return @"Push";
    case GWGitCommandCount:
      return @"Count";
  }
  return @"";
}

BOOL GWGitCommandUsesNetwork(GWGitCommand command)
{
  return command == GWGitCommandPull || command == GWGitCommandPush;
}

NSDictionary *GWGitEnvironment(NSDictionary *base)
{
  NSMutableDictionary *environment = [NSMutableDictionary dictionaryWithDictionary:base];
  /* Nobody could answer a prompt: git fails at once instead. */
  [environment setObject:@"0" forKey:@"GIT_TERMINAL_PROMPT"];
  [environment setObject:@"" forKey:@"GIT_ASKPASS"];
  [environment setObject:@"" forKey:@"SSH_ASKPASS"];
  [environment setObject:@"ssh -o BatchMode=yes" forKey:@"GIT_SSH_COMMAND"];
  [environment setObject:@"true" forKey:@"GIT_EDITOR"];
  [environment setObject:@"cat" forKey:@"GIT_PAGER"];
  /* The output is read, so in a fixed language. */
  [environment setObject:@"C" forKey:@"LC_ALL"];
  return environment;
}

NSArray *GWGitParseStatus(NSData *output)
{
  NSMutableArray *entries = [NSMutableArray array];
  const char *bytes = [output bytes];
  NSUInteger length = [output length];
  NSUInteger start = 0;
  BOOL expectFrom = NO;
  for (NSUInteger i = 0; i < length; i++) {
    if (bytes[i] != '\0') {
      continue;
    }
    NSString *field = [[NSString alloc] initWithBytes:bytes + start
                                               length:i - start
                                             encoding:NSUTF8StringEncoding];
#if !__has_feature(objc_arc)
    [field autorelease];
#endif
    start = i + 1;
    if (field == nil) {
      expectFrom = NO;
      continue;
    }
    if (expectFrom) {
      /* A rename or copy names its source in the next field. */
      NSMutableDictionary *last = [entries lastObject];
      [last setObject:field forKey:@"from"];
      expectFrom = NO;
      continue;
    }
    if ([field length] < 4) {
      continue;
    }
    NSString *status = [field substringToIndex:2];
    [entries
        addObject:[NSMutableDictionary dictionaryWithObjectsAndKeys:status, @"status",
                                                                    [field substringFromIndex:3],
                                                                    @"path", nil]];
    expectFrom = [status hasPrefix:@"R"] || [status hasPrefix:@"C"];
  }
  return entries;
}

const NSUInteger GWGitCountLimit = 100;

@implementation GWGitStatusCounter {
  NSUInteger _limit;
  /* The bytes of the field that has not ended yet. */
  NSMutableData *_pending;
  BOOL _expectFrom;
}

- (instancetype)initWithLimit:(NSUInteger)limit
{
  self = [super init];
  if (self != nil) {
    _limit = limit;
    _pending = [NSMutableData data];
  }
  return self;
}

- (BOOL)reachedLimit
{
  return _count >= _limit;
}

- (void)appendData:(NSData *)chunk
{
  const char *bytes = [chunk bytes];
  NSUInteger length = [chunk length];
  NSUInteger start = 0;
  for (NSUInteger i = 0; i < length && ![self reachedLimit]; i++) {
    if (bytes[i] != '\0') {
      continue;
    }
    [_pending appendBytes:bytes + start length:i - start];
    start = i + 1;
    [self takeField:_pending];
    [_pending setLength:0];
  }
  if (![self reachedLimit] && start < length) {
    [_pending appendBytes:bytes + start length:length - start];
  }
}

/* The same reading of a field as GWGitParseStatus. */
- (void)takeField:(NSData *)data
{
  NSString *field = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
#if !__has_feature(objc_arc)
  [field autorelease];
#endif
  if (field == nil) {
    _expectFrom = NO;
    return;
  }
  if (_expectFrom) {
    /* The source of a rename or copy is not an entry of its own. */
    _expectFrom = NO;
    return;
  }
  if ([field length] < 4) {
    return;
  }
  _count++;
  NSString *status = [field substringToIndex:2];
  _expectFrom = [status hasPrefix:@"R"] || [status hasPrefix:@"C"];
}

@end

const NSTimeInterval GWGitQuietTime = 3;

BOOL GWGitChangeAffectsCount(NSString *root, NSString *folder, BOOL counting,
                             NSTimeInterval sinceCount)
{
  if (![folder isEqualToString:root] && ![folder hasPrefix:[root stringByAppendingString:@"/"]]) {
    return NO;
  }
  NSString *store = [root stringByAppendingPathComponent:@".git"];
  BOOL inStore =
      [folder isEqualToString:store] || [folder hasPrefix:[store stringByAppendingString:@"/"]];
  if (inStore && (counting || sinceCount < GWGitQuietTime)) {
    return NO;
  }
  return YES;
}
