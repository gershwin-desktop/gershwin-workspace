/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWGitRules.h"
#import "GWLocalization.h"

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

/* A branch name, or a clone address, as git is given it: not empty, and not
 * read as an option. */
static NSString *BranchName(NSString *name)
{
  NSString *trimmed =
      [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  return [trimmed length] > 0 && ![trimmed hasPrefix:@"-"] ? trimmed : nil;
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
      /* One line per commit with the branches drawn beside them. */
      [arguments addObjectsFromArray:@[
        @"log", @"--no-color", @"--oneline", @"--graph", @"--decorate", @"--max-count=200"
      ]];
      break;
    case GWGitCommandDiff:
      [arguments addObjectsFromArray:@[ @"diff", @"--no-color" ]];
      break;
    case GWGitCommandDiffStaged:
      [arguments addObjectsFromArray:@[ @"diff", @"--no-color", @"--cached" ]];
      break;
    case GWGitCommandAdd:
      [arguments addObject:@"add"];
      break;
    case GWGitCommandDiscard:
      [arguments addObject:@"checkout"];
      break;
    case GWGitCommandStageAll:
      /* -A takes the new files and the removed ones too. */
      [arguments addObjectsFromArray:@[ @"add", @"-A" ]];
      withPaths = NO;
      break;
    case GWGitCommandUnstageAll:
      [arguments addObjectsFromArray:@[ @"reset", @"-q" ]];
      withPaths = NO;
      break;
    case GWGitCommandCommit: {
      NSString *trimmed = [message
          stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
      if ([trimmed length] == 0) {
        return nil;
      }
      /* What is staged, as git commit does; Add and Stage All stage. */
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
    case GWGitCommandFetch:
      [arguments addObject:@"fetch"];
      withPaths = NO;
      break;
    case GWGitCommandStash:
      [arguments addObject:@"stash"];
      withPaths = NO;
      break;
    case GWGitCommandPopStash:
      [arguments addObjectsFromArray:@[ @"stash", @"pop" ]];
      withPaths = NO;
      break;
    case GWGitCommandRemotes:
      [arguments addObjectsFromArray:@[ @"remote", @"-v" ]];
      withPaths = NO;
      break;
    case GWGitCommandBranchList:
      [arguments addObjectsFromArray:@[ @"branch", @"--format=%(refname:short)" ]];
      withPaths = NO;
      break;
    case GWGitCommandSwitchBranch: {
      NSString *name = BranchName(message);
      if (name == nil) {
        return nil;
      }
      /* The "--" ends the name, so a file of that name is not meant. */
      [arguments addObjectsFromArray:@[ @"checkout", name, @"--" ]];
      withPaths = NO;
      break;
    }
    case GWGitCommandNewBranch: {
      NSString *name = BranchName(message);
      if (name == nil) {
        return nil;
      }
      [arguments addObjectsFromArray:@[ @"checkout", @"-b", name ]];
      withPaths = NO;
      break;
    }
    case GWGitCommandDeleteBranch: {
      NSString *name = BranchName(message);
      if (name == nil) {
        return nil;
      }
      /* -d refuses a branch that is not merged, so no work is lost. */
      [arguments addObjectsFromArray:@[ @"branch", @"-d", name ]];
      withPaths = NO;
      break;
    }
    case GWGitCommandRemoteURL:
      [arguments addObjectsFromArray:@[ @"remote", @"get-url", @"origin" ]];
      withPaths = NO;
      break;
    case GWGitCommandInit:
      [arguments addObject:@"init"];
      withPaths = NO;
      break;
    case GWGitCommandClone: {
      NSString *address = BranchName(message);
      if (address == nil) {
        return nil;
      }
      /* The "--" keeps an address that is no option from being one. */
      [arguments addObjectsFromArray:@[ @"clone", @"--", address ]];
      withPaths = NO;
      break;
    }
    case GWGitCommandCount:
      [arguments addObjectsFromArray:@[ @"status", @"--porcelain=v1", @"-z" ]];
      withPaths = NO;
      break;
    case GWGitCommandBranch:
    case GWGitCommandOpenRemote:
    case GWGitCommandTerminal:
      /* Entries of the menu that are no git command of their own. */
      return nil;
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
      return GWLocalized(@"Status", @"Git menu item");
    case GWGitCommandLog:
      return GWLocalized(@"Log", @"Git menu item");
    case GWGitCommandDiff:
      return GWLocalized(@"Diff", @"Git menu item");
    case GWGitCommandDiffStaged:
      return GWLocalized(@"Diff Staged", @"Git menu item");
    case GWGitCommandAdd:
      return GWLocalized(@"Add", @"Git menu item");
    case GWGitCommandDiscard:
      return GWLocalized(@"Discard Changes...", @"Git menu item");
    case GWGitCommandStageAll:
      return GWLocalized(@"Stage All", @"Git menu item");
    case GWGitCommandUnstageAll:
      return GWLocalized(@"Unstage All", @"Git menu item");
    case GWGitCommandCommit:
      return GWLocalized(@"Commit...", @"Git menu item");
    case GWGitCommandPull:
      return GWLocalized(@"Pull", @"Git menu item");
    case GWGitCommandPush:
      return GWLocalized(@"Push", @"Git menu item");
    case GWGitCommandFetch:
      return GWLocalized(@"Fetch", @"Git menu item");
    case GWGitCommandBranch:
      return GWLocalized(@"Branch", @"Git submenu");
    case GWGitCommandBranchList:
      return GWLocalized(@"Branches", @"Git menu item");
    case GWGitCommandSwitchBranch:
      return GWLocalized(@"Switch to Branch...", @"Git menu item");
    case GWGitCommandNewBranch:
      return GWLocalized(@"New Branch...", @"Git menu item");
    case GWGitCommandDeleteBranch:
      return GWLocalized(@"Delete Branch...", @"Git menu item");
    case GWGitCommandStash:
      return GWLocalized(@"Stash", @"Git menu item");
    case GWGitCommandPopStash:
      return GWLocalized(@"Pop Stash", @"Git menu item");
    case GWGitCommandRemotes:
      return GWLocalized(@"Remotes...", @"Git menu item");
    case GWGitCommandOpenRemote:
    case GWGitCommandRemoteURL:
      return GWLocalized(@"Open Remote", @"Git menu item");
    case GWGitCommandTerminal:
      return GWLocalized(@"Open Terminal Here", @"Git menu item");
    case GWGitCommandInit:
      return GWLocalized(@"Initialize Repository Here", @"Git menu item");
    case GWGitCommandClone:
      return GWLocalized(@"Clone...", @"Git menu item");
    case GWGitCommandCount:
      return @"Count";
  }
  return @"";
}

NSString *GWGitWindowWord(GWGitCommand command)
{
  if (command == GWGitCommandSwitchBranch) {
    return GWLocalized(@"Switch Branch", @"Git window title word");
  }
  if (command == GWGitCommandInit) {
    return GWLocalized(@"Init", @"Git window title word");
  }
  NSString *title = GWGitCommandTitle(command);
  NSRange dots = [title rangeOfString:@"..." options:NSBackwardsSearch];
  return dots.location != NSNotFound && NSMaxRange(dots) == [title length]
             ? [[title substringToIndex:dots.location]
                   stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
             : title;
}

NSArray *GWGitMenuGroups(BOOL selectionHasFiles)
{
  NSMutableArray *groups = [NSMutableArray
      arrayWithObjects:[NSArray
                           arrayWithObjects:[NSNumber numberWithInteger:GWGitCommandStatus],
                                            [NSNumber numberWithInteger:GWGitCommandDiff],
                                            [NSNumber numberWithInteger:GWGitCommandDiffStaged],
                                            [NSNumber numberWithInteger:GWGitCommandLog], nil],
                       [NSArray
                           arrayWithObjects:[NSNumber numberWithInteger:GWGitCommandStageAll],
                                            [NSNumber numberWithInteger:GWGitCommandUnstageAll],
                                            [NSNumber numberWithInteger:GWGitCommandCommit], nil],
                       [NSArray arrayWithObjects:[NSNumber numberWithInteger:GWGitCommandPull],
                                                 [NSNumber numberWithInteger:GWGitCommandPush],
                                                 [NSNumber numberWithInteger:GWGitCommandFetch],
                                                 nil],
                       [NSArray arrayWithObjects:[NSNumber numberWithInteger:GWGitCommandBranch],
                                                 [NSNumber numberWithInteger:GWGitCommandStash],
                                                 [NSNumber numberWithInteger:GWGitCommandPopStash],
                                                 nil],
                       [NSArray
                           arrayWithObjects:[NSNumber numberWithInteger:GWGitCommandRemotes],
                                            [NSNumber numberWithInteger:GWGitCommandOpenRemote],
                                            [NSNumber numberWithInteger:GWGitCommandTerminal], nil],
                       nil];
  if (selectionHasFiles) {
    [groups
        addObject:[NSArray arrayWithObjects:[NSNumber numberWithInteger:GWGitCommandAdd],
                                            [NSNumber numberWithInteger:GWGitCommandDiscard], nil]];
  }
  return groups;
}

NSArray *GWGitPlainFolderCommands(void)
{
  return [NSArray arrayWithObjects:[NSNumber numberWithInteger:GWGitCommandInit],
                                   [NSNumber numberWithInteger:GWGitCommandClone], nil];
}

BOOL GWGitOffersInitClone(NSArray *paths)
{
  BOOL folder = NO;
  return [paths count] == 1 &&
         [[NSFileManager defaultManager] fileExistsAtPath:[paths objectAtIndex:0]
                                              isDirectory:&folder] &&
         folder && GWGitCommonWorkTree(paths) == nil;
}

NSString *GWGitWindowTitle(GWGitCommand command, NSString *treeName, NSString *argument)
{
  if (command == GWGitCommandInit) {
    return GWLocalized(@"Git Init", @"window title");
  }
  if (command == GWGitCommandClone) {
    return [NSString
        stringWithFormat:GWLocalized(@"Git Clone %@", @"window title: address"), argument ?: @""];
  }
  return [NSString stringWithFormat:GWLocalized(@"Git %@ - %@", @"window title: command, folder"),
                                    GWGitWindowWord(command), treeName];
}

NSArray *GWGitBranchCommands(void)
{
  return [NSArray arrayWithObjects:[NSNumber numberWithInteger:GWGitCommandSwitchBranch],
                                   [NSNumber numberWithInteger:GWGitCommandNewBranch],
                                   [NSNumber numberWithInteger:GWGitCommandDeleteBranch], nil];
}

BOOL GWGitCommandUsesNetwork(GWGitCommand command)
{
  return command == GWGitCommandPull || command == GWGitCommandPush ||
         command == GWGitCommandFetch || command == GWGitCommandClone;
}

NSURL *GWGitRemoteWebURL(NSString *remote)
{
  NSString *address =
      [remote stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  NSString *scheme = nil;
  NSString *host = nil;
  NSString *path = nil;
  NSRange marker = [address rangeOfString:@"://"];
  if (marker.location != NSNotFound) {
    scheme = [address substringToIndex:marker.location];
    NSString *rest = [address substringFromIndex:NSMaxRange(marker)];
    NSRange slash = [rest rangeOfString:@"/"];
    if (slash.location == NSNotFound) {
      return nil;
    }
    host = [rest substringToIndex:slash.location];
    path = [rest substringFromIndex:slash.location + 1];
    NSRange login = [host rangeOfString:@"@"];
    if (login.location != NSNotFound) {
      host = [host substringFromIndex:NSMaxRange(login)];
    }
    if ([scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"]) {
      /* The port of a web address is the page's port. */
      scheme = [scheme lowercaseString];
    }
    else if ([scheme isEqualToString:@"ssh"] || [scheme isEqualToString:@"git"]) {
      /* The port of the ssh service is not the web's. */
      NSRange port = [host rangeOfString:@":"];
      if (port.location != NSNotFound) {
        host = [host substringToIndex:port.location];
      }
      scheme = @"https";
    }
    else {
      return nil;
    }
  }
  else {
    /* user@host:path, the short form of ssh. */
    NSRange colon = [address rangeOfString:@":"];
    NSRange slash = [address rangeOfString:@"/"];
    if (colon.location == NSNotFound ||
        (slash.location != NSNotFound && slash.location < colon.location)) {
      return nil;
    }
    host = [address substringToIndex:colon.location];
    path = [address substringFromIndex:colon.location + 1];
    NSRange login = [host rangeOfString:@"@"];
    if (login.location != NSNotFound) {
      host = [host substringFromIndex:NSMaxRange(login)];
    }
    scheme = @"https";
  }
  if ([path hasSuffix:@".git"]) {
    path = [path substringToIndex:[path length] - 4];
  }
  if ([host length] == 0 || [path length] == 0) {
    return nil;
  }
  return [NSURL URLWithString:[NSString stringWithFormat:@"%@://%@/%@", scheme, host, path]];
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
