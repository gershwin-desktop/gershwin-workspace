/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWURLOpener.h"
#import "GWLocalization.h"
#import "GWShortcuts.h"

#pragma mark - Folders (S-SHELL-301)

/* The absolute entries of a colon separated variable; a relative entry
 * means nothing to a process that can change folders, so the XDG
 * specification has it ignored. */
static NSArray *AbsoluteEntries(NSString *value)
{
  NSMutableArray *out = [NSMutableArray array];
  for (NSString *item in [value componentsSeparatedByString:@":"]) {
    if ([item isAbsolutePath] && ![out containsObject:item]) {
      [out addObject:item];
    }
  }
  return out;
}

static NSString *HomeOf(NSDictionary *environment)
{
  NSString *home = [environment objectForKey:@"HOME"];
  return [home isAbsolutePath] ? home : NSHomeDirectory();
}

static NSArray *Directories(NSDictionary *environment, NSString *homeKey, NSString *homeDefault,
                            NSString *listKey, NSString *listDefault)
{
  NSString *first = [environment objectForKey:homeKey];
  if (![first isAbsolutePath]) {
    first = [HomeOf(environment) stringByAppendingPathComponent:homeDefault];
  }
  NSArray *rest = AbsoluteEntries([environment objectForKey:listKey]);
  if ([rest count] == 0) {
    rest = AbsoluteEntries(listDefault);
  }
  NSMutableArray *out = [NSMutableArray arrayWithObject:first];
  for (NSString *dir in rest) {
    if (![out containsObject:dir]) {
      [out addObject:dir];
    }
  }
  return out;
}

NSArray *GWXDGConfigDirectories(NSDictionary *environment)
{
  return Directories(environment, @"XDG_CONFIG_HOME", @".config", @"XDG_CONFIG_DIRS", @"/etc/xdg");
}

NSArray *GWXDGDataDirectories(NSDictionary *environment)
{
  return Directories(environment, @"XDG_DATA_HOME", @".local/share", @"XDG_DATA_DIRS",
                     @"/usr/local/share:/usr/share");
}

#pragma mark - Text helpers

static NSString *Trimmed(NSString *text)
{
  return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
}

/* The lines of a file; a carriage return before the newline is dropped. */
static NSArray *LinesOf(NSString *text)
{
  NSMutableArray *lines = [NSMutableArray array];
  for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
    [lines addObject:[line hasSuffix:@"\r"] ? [line substringToIndex:[line length] - 1] : line];
  }
  return lines;
}

NSString *GWDesktopUnescape(NSString *value)
{
  if ([value rangeOfString:@"\\"].location == NSNotFound) {
    return value;
  }
  NSMutableString *out = [NSMutableString string];
  NSUInteger count = [value length];
  for (NSUInteger i = 0; i < count; i++) {
    unichar c = [value characterAtIndex:i];
    if (c == '\\' && i + 1 < count) {
      unichar next = [value characterAtIndex:i + 1];
      NSString *mapped = next == 's'    ? @" "
                         : next == 'n'  ? @"\n"
                         : next == 't'  ? @"\t"
                         : next == 'r'  ? @"\r"
                         : next == '\\' ? @"\\"
                                        : nil;
      if (mapped != nil) {
        [out appendString:mapped];
        i++;
        continue;
      }
    }
    /* An unknown escape, or a backslash at the end, stays as written
     * (Q-B-0116). */
    [out appendFormat:@"%C", c];
  }
  return out;
}

#pragma mark - Association lists (S-SHELL-303)

/* The items of a list value: split at semicolons, "\;" is one inside an
 * item, empty items are dropped. */
static NSArray *ListItems(NSString *value)
{
  NSMutableArray *items = [NSMutableArray array];
  NSMutableString *item = [NSMutableString string];
  NSUInteger count = [value length];
  for (NSUInteger i = 0; i <= count; i++) {
    unichar c = i < count ? [value characterAtIndex:i] : ';';
    if (c == '\\' && i + 1 < count && [value characterAtIndex:i + 1] == ';') {
      [item appendString:@";"];
      i++;
    }
    else if (c == ';') {
      NSString *done = Trimmed(item);
      if ([done length] > 0) {
        [items addObject:done];
      }
      [item setString:@""];
    }
    else {
      [item appendFormat:@"%C", c];
    }
  }
  return items;
}

NSDictionary *GWParseAssociationList(NSString *text)
{
  NSMutableDictionary *groups = [NSMutableDictionary dictionary];
  NSMutableDictionary *current = nil;
  for (NSString *raw in LinesOf(text)) {
    NSString *line = Trimmed(raw);
    if ([line length] == 0 || [line hasPrefix:@"#"]) {
      continue;
    }
    if ([line hasPrefix:@"["]) {
      if ([line hasSuffix:@"]"] && [line length] > 2) {
        NSString *name = [line substringWithRange:NSMakeRange(1, [line length] - 2)];
        current = [groups objectForKey:name];
        if (current == nil) {
          current = [NSMutableDictionary dictionary];
          [groups setObject:current forKey:name];
        }
      }
      /* A broken group line is lost alone: the lines after it stay in the
       * group before it. */
      continue;
    }
    NSRange eq = [line rangeOfString:@"="];
    if (current == nil || eq.location == NSNotFound || eq.location == 0) {
      continue;
    }
    NSString *key = Trimmed([line substringToIndex:eq.location]);
    if ([key length] == 0 || [current objectForKey:key] != nil) {
      continue;
    }
    [current setObject:ListItems([line substringFromIndex:eq.location + 1]) forKey:key];
  }
  return groups;
}

#pragma mark - Desktop entries (S-SHELL-310)

/* A key name: letters, digits and dashes, then optionally a locale in
 * brackets. */
static BOOL ValidKey(NSString *key)
{
  NSUInteger count = [key length];
  NSUInteger end = count;
  NSRange bracket = [key rangeOfString:@"["];
  if (bracket.location != NSNotFound) {
    if (bracket.location == 0 || ![key hasSuffix:@"]"] || count - bracket.location < 3) {
      return NO;
    }
    NSString *locale =
        [key substringWithRange:NSMakeRange(bracket.location + 1, count - bracket.location - 2)];
    if ([locale rangeOfString:@"["].location != NSNotFound ||
        [locale rangeOfString:@"]"].location != NSNotFound ||
        [locale rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
                .location != NSNotFound) {
      return NO;
    }
    end = bracket.location;
  }
  if (end == 0) {
    return NO;
  }
  for (NSUInteger i = 0; i < end; i++) {
    unichar c = [key characterAtIndex:i];
    BOOL ok =
        (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-';
    if (!ok) {
      return NO;
    }
  }
  return YES;
}

/* The keys of the Desktop Entry group, or nil when the file breaks the
 * format anywhere (S-SHELL-310). */
static NSDictionary *StrictKeys(NSString *text)
{
  NSMutableDictionary *entryKeys = nil;
  NSMutableSet *groupNames = [NSMutableSet set];
  NSMutableSet *seen = nil;
  BOOL inEntry = NO;
  BOOL first = YES;
  for (NSString *raw in LinesOf(text)) {
    NSString *line = Trimmed(raw);
    if ([line length] == 0 || [line hasPrefix:@"#"]) {
      continue;
    }
    if ([line rangeOfString:@"\0"].location != NSNotFound) {
      return nil;
    }
    if ([line hasPrefix:@"["]) {
      if (![line hasSuffix:@"]"] || [line length] < 3) {
        return nil;
      }
      NSString *name = [line substringWithRange:NSMakeRange(1, [line length] - 2)];
      if ([name rangeOfString:@"["].location != NSNotFound ||
          [name rangeOfString:@"]"].location != NSNotFound || [groupNames containsObject:name]) {
        return nil;
      }
      if (first && ![name isEqualToString:@"Desktop Entry"]) {
        return nil;
      }
      first = NO;
      [groupNames addObject:name];
      seen = [NSMutableSet set];
      inEntry = [name isEqualToString:@"Desktop Entry"];
      if (inEntry) {
        entryKeys = [NSMutableDictionary dictionary];
      }
      continue;
    }
    NSRange eq = [line rangeOfString:@"="];
    if (first || seen == nil || eq.location == NSNotFound) {
      return nil;
    }
    NSString *key = Trimmed([line substringToIndex:eq.location]);
    if (!ValidKey(key) || [seen containsObject:key]) {
      return nil;
    }
    [seen addObject:key];
    if (inEntry) {
      NSString *value = [[line substringFromIndex:eq.location + 1]
          stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
      [entryKeys setObject:value forKey:key];
    }
  }
  return entryKeys;
}

/* @(YES), @(NO) or nil for any other text. */
static NSNumber *DesktopBoolean(NSString *value)
{
  if ([value isEqualToString:@"true"]) {
    return @YES;
  }
  if ([value isEqualToString:@"false"]) {
    return @NO;
  }
  return nil;
}

static NSString *ProgramPathList(NSDictionary *environment)
{
  return [AbsoluteEntries([environment objectForKey:@"PATH"]) componentsJoinedByString:@":"];
}

@implementation GWDesktopEntry {
  NSString *_desktopID, *_filePath, *_name, *_exec, *_tryExec, *_icon, *_workingPath;
  NSString *_startupWMClass;
  BOOL _terminal;
}

@synthesize desktopID = _desktopID, filePath = _filePath, name = _name, exec = _exec,
            tryExec = _tryExec, icon = _icon, startupWMClass = _startupWMClass,
            workingPath = _workingPath, terminal = _terminal;

+ (GWDesktopEntry *)entryWithText:(NSString *)text
                         filePath:(NSString *)filePath
                        desktopID:(NSString *)desktopID
{
  NSDictionary *keys = StrictKeys(text);
  if (keys == nil) {
    return nil;
  }
  if (![[keys objectForKey:@"Type"] isEqualToString:@"Application"]) {
    return nil;
  }
  NSString *name = GWDesktopUnescape([keys objectForKey:@"Name"] ?: @"");
  NSString *exec = GWDesktopUnescape([keys objectForKey:@"Exec"] ?: @"");
  if ([name length] == 0 || [Trimmed(exec) length] == 0) {
    return nil;
  }
  NSString *hiddenText = [keys objectForKey:@"Hidden"];
  NSString *terminalText = [keys objectForKey:@"Terminal"];
  NSNumber *hidden = hiddenText != nil ? DesktopBoolean(hiddenText) : @NO;
  NSNumber *terminal = terminalText != nil ? DesktopBoolean(terminalText) : @NO;
  if (hidden == nil || terminal == nil || [hidden boolValue]) {
    return nil;
  }
  NSString *tryExec = [keys objectForKey:@"TryExec"];
  if (tryExec != nil) {
    tryExec = GWDesktopUnescape(tryExec);
    NSString *list = ProgramPathList([[NSProcessInfo processInfo] environment]);
    if (GWShortcutResolveProgram(tryExec, list) == nil) {
      return nil;
    }
  }
  GWDesktopEntry *entry = [[GWDesktopEntry alloc] init];
  entry->_desktopID = [desktopID copy];
  entry->_filePath = [filePath copy];
  entry->_name = name;
  entry->_exec = exec;
  entry->_tryExec = tryExec;
  entry->_icon =
      [keys objectForKey:@"Icon"] != nil ? GWDesktopUnescape([keys objectForKey:@"Icon"]) : nil;
  entry->_startupWMClass = [keys objectForKey:@"StartupWMClass"] != nil
                               ? GWDesktopUnescape([keys objectForKey:@"StartupWMClass"])
                               : nil;
  entry->_workingPath =
      [keys objectForKey:@"Path"] != nil ? GWDesktopUnescape([keys objectForKey:@"Path"]) : nil;
  entry->_terminal = [terminal boolValue];
  return entry;
}

+ (GWDesktopEntry *)entryAtPath:(NSString *)path desktopID:(NSString *)desktopID
{
  NSData *data = [NSData dataWithContentsOfFile:path];
  if (data == nil) {
    return nil;
  }
  NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
  if (text == nil) {
    return nil;
  }
  return [self entryWithText:text filePath:path desktopID:desktopID];
}

- (NSArray *)argumentsForURL:(NSString *)url
{
  BOOL takes = NO;
  NSArray *words = GWDesktopExecWords(_exec, url, _name, _icon, _filePath, &takes);
  /* A command that never receives the address cannot open it. */
  return takes ? words : nil;
}

@end

#pragma mark - Exec (S-SHELL-312)

static BOOL IsReserved(unichar c)
{
  switch (c) {
    case ' ':
    case '\t':
    case '\n':
    case '"':
    case '\'':
    case '\\':
    case '>':
    case '<':
    case '~':
    case '|':
    case '&':
    case ';':
    case '$':
    case '*':
    case '?':
    case '#':
    case '(':
    case ')':
    case '`':
      return YES;
    default:
      return NO;
  }
}

NSArray *GWDesktopExecWords(NSString *exec, NSString *url, NSString *name, NSString *icon,
                            NSString *location, BOOL *takesURL)
{
  if (takesURL != NULL) {
    *takesURL = NO;
  }
  NSString *filePath = nil;
  NSURL *parsed = url != nil ? [NSURL URLWithString:url] : nil;
  if ([parsed isFileURL]) {
    filePath = [parsed path];
  }
  NSMutableArray *words = [NSMutableArray array];
  NSMutableString *word = [NSMutableString string];
  BOOL inWord = NO, quoted = NO, hadCode = NO, hadIcon = NO, usedURL = NO, inQuotes = NO;
  NSUInteger count = [exec length];

  for (NSUInteger i = 0; i < count; i++) {
    unichar c = [exec characterAtIndex:i];
    if (inQuotes) {
      if (c == '"') {
        inQuotes = NO;
      }
      else if (c == '\\' && i + 1 < count) {
        unichar next = [exec characterAtIndex:i + 1];
        if (next == '"' || next == '`' || next == '$' || next == '\\') {
          [word appendFormat:@"%C", next];
          i++;
        }
        else {
          /* An unknown escape stays as written. */
          [word appendString:@"\\"];
        }
      }
      else if (c == '%') {
        /* Field codes in quotes are undefined by the specification; only
         * the escaped percent sign is understood. */
        if (i + 1 < count && [exec characterAtIndex:i + 1] == '%') {
          [word appendString:@"%"];
          i++;
        }
        else {
          return nil;
        }
      }
      else {
        [word appendFormat:@"%C", c];
      }
      continue;
    }
    if (c == ' ') {
      if (inWord) {
        if (hadIcon) {
          if (icon != nil && [icon length] > 0) {
            [words addObject:@"--icon"];
            [words addObject:icon];
          }
        }
        else if (quoted || [word length] > 0) {
          if ([words count] == 0 && hadCode) {
            return nil;
          }
          [words addObject:[word copy]];
        }
        [word setString:@""];
        inWord = quoted = hadCode = hadIcon = NO;
      }
      continue;
    }
    inWord = YES;
    if (c == '"') {
      inQuotes = YES;
      quoted = YES;
    }
    else if (c == '%') {
      if (i + 1 >= count) {
        return nil;
      }
      unichar code = [exec characterAtIndex:++i];
      switch (code) {
        case '%':
          [word appendString:@"%"];
          break;
        case 'u':
        case 'U':
          [word appendString:url ?: @""];
          usedURL = hadCode = YES;
          break;
        case 'f':
        case 'F':
          if (filePath == nil && url != nil) {
            return nil;
          }
          [word appendString:filePath ?: @""];
          usedURL = hadCode = YES;
          break;
        case 'i':
          /* Two words, so only a word of its own can be one. */
          if ([word length] > 0 || quoted ||
              (i + 1 < count && [exec characterAtIndex:i + 1] != ' ')) {
            return nil;
          }
          hadIcon = hadCode = YES;
          break;
        case 'c':
          [word appendString:name ?: @""];
          hadCode = YES;
          break;
        case 'k':
          [word appendString:location ?: @""];
          hadCode = YES;
          break;
        case 'd':
        case 'D':
        case 'n':
        case 'N':
        case 'v':
        case 'm':
          /* Deprecated codes expand to nothing. */
          hadCode = YES;
          break;
        default:
          return nil;
      }
    }
    else if (IsReserved(c)) {
      return nil;
    }
    else {
      [word appendFormat:@"%C", c];
    }
  }
  if (inQuotes) {
    return nil;
  }
  if (inWord) {
    if (hadIcon) {
      if (icon != nil && [icon length] > 0) {
        [words addObject:@"--icon"];
        [words addObject:icon];
      }
    }
    else if (quoted || [word length] > 0) {
      if ([words count] == 0 && hadCode) {
        return nil;
      }
      [words addObject:[word copy]];
    }
  }
  if ([words count] == 0) {
    return nil;
  }
  if (takesURL != NULL) {
    *takesURL = usedURL;
  }
  return words;
}

#pragma mark - Handler lookup (S-SHELL-304 to S-SHELL-308)

static BOOL ValidScheme(NSString *scheme)
{
  NSUInteger count = [scheme length];
  if (count == 0) {
    return NO;
  }
  for (NSUInteger i = 0; i < count; i++) {
    unichar c = [scheme characterAtIndex:i];
    BOOL letter = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z');
    BOOL more = (c >= '0' && c <= '9') || c == '+' || c == '-' || c == '.';
    if (!(letter || (i > 0 && more))) {
      return NO;
    }
  }
  return YES;
}

static NSDictionary *ReadList(NSString *path)
{
  NSData *data = [NSData dataWithContentsOfFile:path];
  NSString *text =
      data != nil ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
  return text != nil ? GWParseAssociationList(text) : nil;
}

NSArray *GWURLSchemeCandidates(NSString *scheme, NSDictionary *environment)
{
  scheme = [scheme lowercaseString];
  if (!ValidScheme(scheme)) {
    return @[];
  }
  NSString *mime = [@"x-scheme-handler/" stringByAppendingString:scheme];

  /* The files of the specification in order of precedence: the config
   * folders, then the applications folder of each data folder, each with the
   * lists named for the desktop first and then (data folders only) the
   * cache. */
  NSMutableArray *desktopFiles = [NSMutableArray array];
  for (NSString *desktop in [[[environment objectForKey:@"XDG_CURRENT_DESKTOP"] lowercaseString]
           componentsSeparatedByString:@":"]) {
    if ([desktop length] > 0 && [desktop rangeOfString:@"/"].location == NSNotFound) {
      [desktopFiles addObject:[desktop stringByAppendingString:@"-mimeapps.list"]];
    }
  }
  [desktopFiles addObject:@"mimeapps.list"];

  NSMutableArray *sources = [NSMutableArray array]; /* @[path, isCache] */
  for (NSString *dir in GWXDGConfigDirectories(environment)) {
    for (NSString *file in desktopFiles) {
      [sources addObject:@[ [dir stringByAppendingPathComponent:file], @NO ]];
    }
  }
  for (NSString *dir in GWXDGDataDirectories(environment)) {
    NSString *apps = [dir stringByAppendingPathComponent:@"applications"];
    for (NSString *file in desktopFiles) {
      [sources addObject:@[ [apps stringByAppendingPathComponent:file], @NO ]];
    }
    [sources addObject:@[ [apps stringByAppendingPathComponent:@"mimeinfo.cache"], @YES ]];
  }

  NSMutableArray *defaults = [NSMutableArray array];
  NSMutableArray *others = [NSMutableArray array];
  NSMutableSet *removed = [NSMutableSet set];
  for (NSArray *source in sources) {
    NSDictionary *groups = ReadList([source objectAtIndex:0]);
    if (groups == nil) {
      continue;
    }
    BOOL cache = [[source objectAtIndex:1] boolValue];
    if (!cache) {
      for (NSString *item in [[groups objectForKey:@"Default Applications"] objectForKey:mime]) {
        if (![removed containsObject:item]) {
          [defaults addObject:item];
        }
      }
      for (NSString *item in [[groups objectForKey:@"Added Associations"] objectForKey:mime]) {
        if (![removed containsObject:item]) {
          [others addObject:item];
        }
      }
    }
    else {
      for (NSString *item in [[groups objectForKey:@"MIME Cache"] objectForKey:mime]) {
        if (![removed containsObject:item]) {
          [others addObject:item];
        }
      }
    }
    /* A removal reaches only lists of lower precedence, so it is noted
     * after this file's own entries were taken. */
    [removed addObjectsFromArray:[[groups objectForKey:@"Removed Associations"] objectForKey:mime]];
  }
  NSMutableArray *result = [NSMutableArray array];
  for (NSString *item in [defaults arrayByAddingObjectsFromArray:others]) {
    if (![result containsObject:item]) {
      [result addObject:item];
    }
  }
  return result;
}

/* The entry at folder/rest, where a dash of rest may stand for a
 * subfolder (the desktop file id rules). */
static GWDesktopEntry *EntryUnder(NSString *folder, NSString *rest, NSString *desktopID)
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *path = [folder stringByAppendingPathComponent:rest];
  BOOL isFolder = NO;
  if ([files fileExistsAtPath:path isDirectory:&isFolder] && !isFolder) {
    GWDesktopEntry *entry = [GWDesktopEntry entryAtPath:path desktopID:desktopID];
    if (entry != nil) {
      return entry;
    }
  }
  NSUInteger count = [rest length];
  for (NSUInteger i = 0; i < count; i++) {
    if ([rest characterAtIndex:i] != '-' || i == 0 || i + 1 == count) {
      continue;
    }
    NSString *sub = [folder stringByAppendingPathComponent:[rest substringToIndex:i]];
    if ([files fileExistsAtPath:sub isDirectory:&isFolder] && isFolder) {
      GWDesktopEntry *entry = EntryUnder(sub, [rest substringFromIndex:i + 1], desktopID);
      if (entry != nil) {
        return entry;
      }
    }
  }
  return nil;
}

GWDesktopEntry *GWDesktopEntryForID(NSString *desktopID, NSDictionary *environment)
{
  if (![desktopID hasSuffix:@".desktop"] || [desktopID hasPrefix:@"."] ||
      [desktopID rangeOfString:@"/"].location != NSNotFound) {
    return nil;
  }
  for (NSString *dir in GWXDGDataDirectories(environment)) {
    GWDesktopEntry *entry =
        EntryUnder([dir stringByAppendingPathComponent:@"applications"], desktopID, desktopID);
    if (entry != nil) {
      return entry;
    }
  }
  return nil;
}

GWDesktopEntry *GWURLHandlerForURL(NSString *url, NSDictionary *environment, NSArray **argv)
{
  if (argv != NULL) {
    *argv = nil;
  }
  NSString *scheme = [[NSURL URLWithString:url] scheme];
  NSString *path = ProgramPathList(environment);
  for (NSString *identifier in GWURLSchemeCandidates(scheme, environment)) {
    GWDesktopEntry *entry = GWDesktopEntryForID(identifier, environment);
    /* Nothing here can run a terminal program, so such an entry is not a
     * candidate. */
    if (entry == nil || [entry terminal]) {
      continue;
    }
    NSArray *words = [entry argumentsForURL:url];
    NSString *program =
        words != nil ? GWShortcutResolveProgram([words objectAtIndex:0], path) : nil;
    if (program == nil) {
      continue;
    }
    if (argv != NULL) {
      NSMutableArray *full = [words mutableCopy];
      [full replaceObjectAtIndex:0 withObject:program];
      *argv = full;
    }
    return entry;
  }
  return nil;
}

NSArray *GWDesktopLaunchCommand(GWDesktopEntry *entry, NSDictionary *environment)
{
  NSArray *words =
      GWDesktopExecWords([entry exec], nil, [entry name], [entry icon], [entry filePath], NULL);
  NSString *program =
      words != nil ? GWShortcutResolveProgram([words objectAtIndex:0], ProgramPathList(environment))
                   : nil;
  if (program == nil) {
    return nil;
  }
  NSMutableArray *full = [words mutableCopy];
  [full replaceObjectAtIndex:0 withObject:program];
  return full;
}

NSString *GWDesktopIconPath(NSString *icon, NSArray *directories)
{
  NSFileManager *files = [NSFileManager defaultManager];
  if ([icon length] == 0) {
    return nil;
  }
  if ([icon isAbsolutePath]) {
    return [files fileExistsAtPath:icon] ? icon : nil;
  }
  /* Icon names often have dots; only a picture type is a file name. */
  NSArray *names =
      [@[ @"png", @"xpm" ] containsObject:[[icon pathExtension] lowercaseString]] ? @[ icon ] : @[
        [icon stringByAppendingPathExtension:@"png"],
        [icon stringByAppendingPathExtension:@"xpm"]
      ];
  NSArray *folders = @[
    @"icons/hicolor/128x128/apps", @"icons/hicolor/256x256/apps", @"icons/hicolor/64x64/apps",
    @"icons/hicolor/48x48/apps", @"icons/hicolor/32x32/apps", @"pixmaps", @"icons"
  ];
  for (NSString *folder in folders) {
    for (NSString *directory in directories) {
      for (NSString *name in names) {
        NSString *path =
            [[directory stringByAppendingPathComponent:folder] stringByAppendingPathComponent:name];
        if ([files fileExistsAtPath:path]) {
          return path;
        }
      }
    }
  }
  return nil;
}

NSString *GWNoURLHandlerTitle(NSString *scheme)
{
  return [NSString
      stringWithFormat:GWLocalized(@"No application opens %@ links.", @"alert: URL scheme"),
                       scheme];
}

NSString *GWNoURLHandlerMessage(NSString *url)
{
  return [NSString stringWithFormat:@"%@ was not opened. Install an application for this kind of "
                                    @"link, or choose one in the preferences of the desktop.",
                                    url];
}
