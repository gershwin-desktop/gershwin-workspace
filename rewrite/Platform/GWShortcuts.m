/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWShortcuts.h"

#include <unistd.h>

NSString *const GWShortcutRejectInvalid = @"invalid";
NSString *const GWShortcutRejectDuplicate = @"duplicate";
NSString *const GWShortcutRejectEmptyCommand = @"empty command";
NSString *const GWShortcutRejectInUse = @"in use";

/* The modifier a word names, 0 when it names none. */
static GWKeyModifiers ModifierNamed(NSString *word)
{
  if ([word isEqualToString:@"shift"]) {
    return GWKeyModifierShift;
  }
  if ([word isEqualToString:@"ctrl"] || [word isEqualToString:@"control"]) {
    return GWKeyModifierControl;
  }
  /* The Command key of the desktop is the Alt key (Q-B-0032), which X
   * calls Mod1. */
  if ([word isEqualToString:@"cmd"] || [word isEqualToString:@"command"] ||
      [word isEqualToString:@"mod1"]) {
    return GWKeyModifierCommand;
  }
  /* The pane records the Alternate key of the toolkit as "alt". */
  if ([word isEqualToString:@"alt"] || [word isEqualToString:@"option"]) {
    return GWKeyModifierOption;
  }
  if ([word isEqualToString:@"super"] || [word isEqualToString:@"win"] ||
      [word isEqualToString:@"mod4"]) {
    return GWKeyModifierSuper;
  }
  if ([word isEqualToString:@"mod2"]) {
    return GWKeyModifierMod2;
  }
  if ([word isEqualToString:@"mod3"]) {
    return GWKeyModifierMod3;
  }
  if ([word isEqualToString:@"mod5"]) {
    return GWKeyModifierMod5;
  }
  return 0;
}

/* The names of keys the pane and the users write, to the one name the
 * window system uses (lower case).  A character that cannot be told apart
 * from a separator is written by its name. */
static NSDictionary *KeyAliases(void)
{
  static NSDictionary *aliases;
  if (aliases == nil) {
    aliases = @{
      @"volume_up" : @"xf86audioraisevolume",
      @"volume_down" : @"xf86audiolowervolume",
      @"volume_mute" : @"xf86audiomute",
      @"mic_mute" : @"xf86audiomicmute",
      @"play" : @"xf86audioplay",
      @"play_pause" : @"xf86audioplay",
      @"pause" : @"pause",
      @"media_pause" : @"xf86audiopause",
      @"media_stop" : @"xf86audiostop",
      @"media_next" : @"xf86audionext",
      @"media_prev" : @"xf86audioprev",
      @"media_previous" : @"xf86audioprev",
      @"brightness_up" : @"xf86monbrightnessup",
      @"brightness_down" : @"xf86monbrightnessdown",
      @"esc" : @"escape",
      @"enter" : @"return",
      @"+" : @"plus",
      @"-" : @"minus",
      @"," : @"comma",
      @"." : @"period",
      @"/" : @"slash",
      @"\\" : @"backslash",
      @";" : @"semicolon",
      @"'" : @"apostrophe",
      @"=" : @"equal",
      @"[" : @"bracketleft",
      @"]" : @"bracketright",
      @"`" : @"grave"
    };
  }
  return aliases;
}

/* Keys that may be grabbed without a modifier: the multimedia keys, which
 * the pane documents without one, and Print.  Any other bare key would be
 * taken from every program. */
static BOOL NeedsNoModifier(NSString *key)
{
  return [key hasPrefix:@"xf86"] || [key isEqualToString:@"print"];
}

NSArray *GWShortcutKeysymNames(NSString *keyName)
{
  static NSDictionary *exact;
  if (exact == nil) {
    exact = @{
      @"backspace" : @"BackSpace",
      @"xf86audioraisevolume" : @"XF86AudioRaiseVolume",
      @"xf86audiolowervolume" : @"XF86AudioLowerVolume",
      @"xf86audiomute" : @"XF86AudioMute",
      @"xf86audiomicmute" : @"XF86AudioMicMute",
      @"xf86audioplay" : @"XF86AudioPlay",
      @"xf86audiopause" : @"XF86AudioPause",
      @"xf86audiostop" : @"XF86AudioStop",
      @"xf86audionext" : @"XF86AudioNext",
      @"xf86audioprev" : @"XF86AudioPrev",
      @"xf86monbrightnessup" : @"XF86MonBrightnessUp",
      @"xf86monbrightnessdown" : @"XF86MonBrightnessDown"
    };
  }
  NSMutableArray *names = [NSMutableArray array];
  NSString *special = [exact objectForKey:keyName];
  if (special != nil) {
    [names addObject:special];
  }
  [names addObject:keyName];
  /* X writes Page_Up, KP_Enter, F5 and Return with capitals. */
  NSMutableArray *parts = [NSMutableArray array];
  for (NSString *part in [keyName componentsSeparatedByString:@"_"]) {
    [parts addObject:[part capitalizedString]];
  }
  NSString *capitalized = [parts componentsJoinedByString:@"_"];
  if ([keyName hasPrefix:@"kp_"]) {
    capitalized = [@"KP_" stringByAppendingString:[capitalized substringFromIndex:3]];
  }
  if (![names containsObject:capitalized]) {
    [names addObject:capitalized];
  }
  return names;
}

@implementation GWKeyCombo {
  NSString *_keyName;
  GWKeyModifiers _modifiers;
}

@synthesize keyName = _keyName;
@synthesize modifiers = _modifiers;

+ (GWKeyCombo *)comboWithString:(NSString *)text
{
  if (![text isKindOfClass:[NSString class]]) {
    return nil;
  }
  NSCharacterSet *blanks = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  /* The pane writes a plus sign between the parts; older lines have a
   * minus sign.  A separator at the end is the key itself. */
  NSString *separator = [text rangeOfString:@"+"].location != NSNotFound ? @"+" : @"-";
  NSMutableArray *parts = [[text componentsSeparatedByString:separator] mutableCopy];
  GWKeyModifiers modifiers = 0;
  NSString *key = nil;

  if ([parts count] > 1 && [[parts lastObject] length] == 0) {
    [parts removeLastObject];
    [parts replaceObjectAtIndex:[parts count] - 1 withObject:separator];
  }
  for (NSString *part in parts) {
    NSString *word = [[part stringByTrimmingCharactersInSet:blanks] lowercaseString];
    if ([word length] == 0 || [word rangeOfCharacterFromSet:blanks].location != NSNotFound) {
      return nil;
    }
    GWKeyModifiers modifier = ModifierNamed(word);
    if (modifier != 0) {
      modifiers |= modifier;
    }
    else if (key == nil) {
      key = [KeyAliases() objectForKey:word] ?: word;
    }
    else {
      return nil;
    }
  }
  if (key == nil || (modifiers == 0 && !NeedsNoModifier(key))) {
    return nil;
  }
  GWKeyCombo *combo = [[GWKeyCombo alloc] init];
  combo->_keyName = [key copy];
  combo->_modifiers = modifiers;
  return combo;
}

- (NSString *)canonicalString
{
  NSMutableArray *words = [NSMutableArray array];
  static const struct {
    GWKeyModifiers bit;
    const char *word;
  } order[] = { { GWKeyModifierControl, "ctrl" },  { GWKeyModifierShift, "shift" },
                { GWKeyModifierOption, "option" }, { GWKeyModifierCommand, "cmd" },
                { GWKeyModifierSuper, "super" },   { GWKeyModifierMod2, "mod2" },
                { GWKeyModifierMod3, "mod3" },     { GWKeyModifierMod5, "mod5" } };
  for (size_t i = 0; i < sizeof(order) / sizeof(order[0]); i++) {
    if (_modifiers & order[i].bit) {
      [words addObject:[NSString stringWithUTF8String:order[i].word]];
    }
  }
  [words addObject:_keyName];
  return [words componentsJoinedByString:@"+"];
}

@end

@implementation GWShortcutEntry {
  GWKeyCombo *_combo;
  NSString *_command;
}

@synthesize combo = _combo;
@synthesize command = _command;

- (instancetype)initWithCombo:(GWKeyCombo *)combo command:(NSString *)command
{
  self = [super init];
  if (self != nil) {
    _combo = combo;
    _command = [command copy];
  }
  return self;
}

@end

@implementation GWShortcutRejection {
  NSString *_text;
  NSString *_reason;
}

@synthesize text = _text;
@synthesize reason = _reason;

+ (instancetype)rejectionWithText:(NSString *)text reason:(NSString *)reason
{
  GWShortcutRejection *rejection = [[GWShortcutRejection alloc] init];
  rejection->_text = [text copy];
  rejection->_reason = [reason copy];
  return rejection;
}

@end

@implementation GWShortcutTable

+ (NSArray *)entriesFromDictionary:(NSDictionary *)table rejections:(NSArray **)rejections
{
  NSMutableArray *entries = [NSMutableArray array];
  NSMutableArray *refused = [NSMutableArray array];
  NSMutableSet *seen = [NSMutableSet set];

  if ([table isKindOfClass:[NSDictionary class]]) {
    /* Sorted, so that the spelling kept of two for one combination does
     * not depend on the order of a hash table (Q-B-0034). */
    NSArray *texts = [[table allKeys] sortedArrayUsingSelector:@selector(compare:)];
    for (id text in texts) {
      id command = [table objectForKey:text];
      GWKeyCombo *combo =
          [text isKindOfClass:[NSString class]] ? [GWKeyCombo comboWithString:text] : nil;
      if (combo == nil) {
        [refused addObject:[GWShortcutRejection rejectionWithText:[text description]
                                                           reason:GWShortcutRejectInvalid]];
        continue;
      }
      NSString *line =
          [command isKindOfClass:[NSString class]]
              ? [command stringByTrimmingCharactersInSet:[NSCharacterSet
                                                             whitespaceAndNewlineCharacterSet]]
              : @"";
      if ([line length] == 0) {
        [refused addObject:[GWShortcutRejection rejectionWithText:text
                                                           reason:GWShortcutRejectEmptyCommand]];
      }
      else if ([seen containsObject:[combo canonicalString]]) {
        [refused addObject:[GWShortcutRejection rejectionWithText:text
                                                           reason:GWShortcutRejectDuplicate]];
      }
      else {
        [seen addObject:[combo canonicalString]];
        [entries addObject:[[GWShortcutEntry alloc] initWithCombo:combo command:line]];
      }
    }
  }
  if (rejections != NULL) {
    *rejections = refused;
  }
  return entries;
}

/* The pairs of a list as strings that compare. */
static NSSet *PairsOf(NSArray *entries)
{
  NSMutableSet *pairs = [NSMutableSet set];
  for (GWShortcutEntry *entry in entries) {
    [pairs addObject:[NSString stringWithFormat:@"%@\n%@", [[entry combo] canonicalString],
                                                [entry command]]];
  }
  return pairs;
}

+ (BOOL)entries:(NSArray *)first differFromEntries:(NSArray *)second
{
  return ![PairsOf(first) isEqualToSet:PairsOf(second)];
}

@end

@implementation GWShortcutState {
  GWShortcutPhase _phase;
}

@synthesize phase = _phase;

- (BOOL)start
{
  if (_phase != GWShortcutPhaseStopped) {
    return NO;
  }
  _phase = GWShortcutPhaseRunning;
  return YES;
}

- (BOOL)stop
{
  if (_phase == GWShortcutPhaseStopped) {
    return NO;
  }
  _phase = GWShortcutPhaseStopped;
  return YES;
}

- (BOOL)suspend
{
  if (_phase != GWShortcutPhaseRunning) {
    return NO;
  }
  _phase = GWShortcutPhaseSuspended;
  return YES;
}

- (BOOL)resume
{
  if (_phase != GWShortcutPhaseSuspended) {
    return NO;
  }
  _phase = GWShortcutPhaseRunning;
  return YES;
}

- (BOOL)reconfigure
{
  if (_phase == GWShortcutPhaseStopped) {
    return NO;
  }
  _phase = GWShortcutPhaseRunning;
  return YES;
}

@end

NSArray *GWShortcutSplitCommandLine(NSString *line)
{
  if (![line isKindOfClass:[NSString class]]) {
    return nil;
  }
  NSMutableArray *words = [NSMutableArray array];
  NSMutableString *word = [NSMutableString string];
  BOOL inWord = NO;
  unichar quote = 0;
  NSUInteger length = [line length];

  for (NSUInteger i = 0; i < length; i++) {
    unichar c = [line characterAtIndex:i];
    if (quote == '\'') {
      if (c == '\'') {
        quote = 0;
      }
      else {
        [word appendFormat:@"%C", c];
      }
    }
    else if (c == '\\') {
      if (i + 1 >= length) {
        return nil;
      }
      [word appendFormat:@"%C", [line characterAtIndex:++i]];
      inWord = YES;
    }
    else if (quote == '"') {
      if (c == '"') {
        quote = 0;
      }
      else {
        [word appendFormat:@"%C", c];
      }
    }
    else if (c == '\'' || c == '"') {
      quote = c;
      inWord = YES;
    }
    else if (c == ' ' || c == '\t' || c == '\n' || c == '\r') {
      if (inWord) {
        [words addObject:[word copy]];
        [word setString:@""];
        inWord = NO;
      }
    }
    else {
      [word appendFormat:@"%C", c];
      inWord = YES;
    }
  }
  if (quote != 0) {
    return nil;
  }
  if (inWord) {
    [words addObject:[word copy]];
  }
  return [words count] > 0 ? words : nil;
}

NSDictionary *GWShortcutMergeTables(NSArray *tables)
{
  NSMutableDictionary *merged = [NSMutableDictionary dictionary];
  for (id table in tables) {
    if ([table isKindOfClass:[NSDictionary class]]) {
      [merged addEntriesFromDictionary:table];
    }
  }
  return merged;
}

NSDictionary *GWShortcutTableFromPayload(NSArray *shortcuts)
{
  if (![shortcuts isKindOfClass:[NSArray class]]) {
    return nil;
  }
  NSMutableDictionary *table = [NSMutableDictionary dictionary];
  for (id line in shortcuts) {
    id key = [line isKindOfClass:[NSDictionary class]] ? [line objectForKey:@"key"] : nil;
    id command = [line isKindOfClass:[NSDictionary class]] ? [line objectForKey:@"command"] : nil;
    if (![key isKindOfClass:[NSString class]] || ![command isKindOfClass:[NSString class]]) {
      return nil;
    }
    [table setObject:command forKey:key];
  }
  return table;
}

NSString *GWShortcutResolveProgram(NSString *program, NSString *path)
{
  if ([program length] == 0) {
    return nil;
  }
  if ([program hasPrefix:@"~"]) {
    program = [program stringByExpandingTildeInPath];
  }
  NSFileManager *files = [NSFileManager defaultManager];
  BOOL isFolder = NO;

  if ([program isAbsolutePath]) {
    return ([files fileExistsAtPath:program isDirectory:&isFolder] && !isFolder &&
            [files isExecutableFileAtPath:program])
               ? program
               : nil;
  }
  /* A relative path with a slash would depend on the current folder of
   * Workspace, which means nothing to the user. */
  if ([program rangeOfString:@"/"].location != NSNotFound) {
    return nil;
  }
  for (NSString *folder in [path componentsSeparatedByString:@":"]) {
    if ([folder length] == 0) {
      continue;
    }
    NSString *candidate = [folder stringByAppendingPathComponent:program];
    if ([files fileExistsAtPath:candidate isDirectory:&isFolder] && !isFolder &&
        [files isExecutableFileAtPath:candidate]) {
      return candidate;
    }
  }
  return nil;
}
