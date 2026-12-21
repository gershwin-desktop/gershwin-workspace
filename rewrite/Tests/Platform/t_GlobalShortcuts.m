/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The pure parts of the global shortcuts: the spelling of a key
 * combination, the table, the state machine, the command line split and
 * the program lookup (S-SHELL-211 to S-SHELL-216; Q-B-0032, Q-B-0033,
 * Q-B-0034). */

#import "GWShortcuts.h"
#import "Testing.h"
#include <sys/stat.h>
#include <unistd.h>

int main(void)
{
  @autoreleasepool {
    START_SET("S-SHELL-211 combination spelling")
    GWKeyCombo *combo = [GWKeyCombo comboWithString:@"Cmd+Space"];
    PASS(combo != nil, "Cmd+Space parses");
    PASS([[combo keyName] isEqualToString:@"space"], "the key is lowercase");
    PASS([combo modifiers] == GWKeyModifierCommand, "cmd is the Command modifier (Q-B-0032)");
    PASS([[GWKeyCombo comboWithString:@"command+space"] modifiers] == GWKeyModifierCommand,
         "command is the same modifier");
    PASS([[GWKeyCombo comboWithString:@"alt+space"] modifiers] == GWKeyModifierOption,
         "alt is Option, as the preferences pane records the Option key");
    PASS([[GWKeyCombo comboWithString:@"option+a"] modifiers] == GWKeyModifierOption,
         "option is Option");
    PASS([[GWKeyCombo comboWithString:@"mod1+a"] modifiers] == GWKeyModifierCommand,
         "mod1 is the X modifier of the Command key");
    PASS([[GWKeyCombo comboWithString:@"mod4+a"] modifiers] == GWKeyModifierSuper &&
             [[GWKeyCombo comboWithString:@"super+a"] modifiers] == GWKeyModifierSuper &&
             [[GWKeyCombo comboWithString:@"win+a"] modifiers] == GWKeyModifierSuper,
         "mod4, super and win are Super");
    PASS([[GWKeyCombo comboWithString:@"mod3+mod5+a"] modifiers] ==
             (GWKeyModifierMod3 | GWKeyModifierMod5),
         "mod3 and mod5 are raw modifiers");
    PASS([[[GWKeyCombo comboWithString:@" Shift + CTRL + cmd + W "] canonicalString]
             isEqualToString:@"ctrl+shift+cmd+w"],
         "blanks are ignored and the canonical spelling has a fixed modifier order");
    PASS([[[GWKeyCombo comboWithString:@"ctrl+alt+shift+cmd+t"] canonicalString]
             isEqualToString:@"ctrl+shift+option+cmd+t"],
         "all four main modifiers in canonical order");
    PASS([[[GWKeyCombo comboWithString:@"cmd-space"] canonicalString] isEqualToString:@"cmd+space"],
         "the older minus separator is read");
    PASS([[[GWKeyCombo comboWithString:@"cmd++"] canonicalString] isEqualToString:@"cmd+plus"],
         "a trailing plus is the plus key");
    PASS([[[GWKeyCombo comboWithString:@"cmd+-"] canonicalString] isEqualToString:@"cmd+minus"],
         "a trailing minus after a plus is the minus key");
    PASS([[[GWKeyCombo comboWithString:@"ctrl+F5"] keyName] isEqualToString:@"f5"],
         "pane key names are read in any case");
    PASS([[[GWKeyCombo comboWithString:@"cmd+Page_Up"] keyName] isEqualToString:@"page_up"],
         "a key name with an underscore");
    PASS([[[GWKeyCombo comboWithString:@"volume_up"] keyName]
             isEqualToString:@"xf86audioraisevolume"],
         "a multimedia key is read under its X name");
    PASS([[GWKeyCombo comboWithString:@"volume_up"] modifiers] == 0, "and needs no modifier");
    PASS([GWKeyCombo comboWithString:@"volume_mute"] != nil &&
             [GWKeyCombo comboWithString:@"volume_down"] != nil &&
             [GWKeyCombo comboWithString:@"print"] != nil,
         "the other multimedia keys and Print need none either");
    PASS([GWKeyCombo comboWithString:@"shift+volume_up"] != nil, "but may have one");
    PASS([GWKeyCombo comboWithString:@"space"] == nil,
         "an ordinary key without a modifier is refused");
    PASS([GWKeyCombo comboWithString:@"cmd+"] == nil, "a combination without a key is refused");
    PASS([GWKeyCombo comboWithString:@"cmd+a+b"] == nil, "two keys are refused");
    PASS([GWKeyCombo comboWithString:@"cmd+shift"] == nil, "only modifiers are refused");
    PASS([GWKeyCombo comboWithString:@""] == nil, "empty text is refused");
    PASS([GWKeyCombo comboWithString:nil] == nil, "nil is refused");
    END_SET("S-SHELL-211 combination spelling")

    START_SET("S-SHELL-211 key names for the window system")
    NSArray *names = GWShortcutKeysymNames(@"page_up");
    PASS([names containsObject:@"Page_Up"] && [names containsObject:@"page_up"],
         "page_up is tried as Page_Up");
    PASS([GWShortcutKeysymNames(@"backspace") containsObject:@"BackSpace"], "BackSpace");
    PASS([GWShortcutKeysymNames(@"xf86audioraisevolume") containsObject:@"XF86AudioRaiseVolume"],
         "XF86AudioRaiseVolume");
    PASS([GWShortcutKeysymNames(@"f5") containsObject:@"F5"], "F5");
    PASS([GWShortcutKeysymNames(@"kp_enter") containsObject:@"KP_Enter"], "KP_Enter");
    PASS([GWShortcutKeysymNames(@"w") containsObject:@"w"], "a letter as it is");
    END_SET("S-SHELL-211 key names for the window system")

    START_SET("S-SHELL-212 table")
    NSArray *rejected = nil;
    NSDictionary *table = @{
      @"cmd+space" : @"/usr/bin/true",
      @"Command+Space" : @"/usr/bin/false",
      @"ctrl+cmd+t" : @"xterm -e top",
      @"nonsense" : @"/bin/ls",
      @"cmd+x" : @"   "
    };
    NSArray *entries = [GWShortcutTable entriesFromDictionary:table rejections:&rejected];
    NSMutableArray *kept = [NSMutableArray array];
    for (GWShortcutEntry *entry in entries) {
      [kept addObject:[[entry combo] canonicalString]];
    }
    PASS([entries count] == 2, "two lines are usable");
    PASS([kept containsObject:@"cmd+space"] && [kept containsObject:@"ctrl+cmd+t"],
         "the usable lines are kept");
    GWShortcutEntry *space = nil;
    for (GWShortcutEntry *entry in entries) {
      if ([[[entry combo] canonicalString] isEqualToString:@"cmd+space"]) {
        space = entry;
      }
    }
    PASS([[space command] isEqualToString:@"/usr/bin/false"],
         "of two spellings of one combination the first by text order is kept (Q-B-0034)");
    NSMutableDictionary *reasons = [NSMutableDictionary dictionary];
    for (GWShortcutRejection *rejection in rejected) {
      [reasons setObject:[rejection reason] forKey:[rejection text]];
    }
    PASS([[reasons objectForKey:@"cmd+space"] isEqualToString:GWShortcutRejectDuplicate],
         "the second spelling is reported as a duplicate");
    PASS([[reasons objectForKey:@"nonsense"] isEqualToString:GWShortcutRejectInvalid],
         "a bad combination is reported");
    PASS([[reasons objectForKey:@"cmd+x"] isEqualToString:GWShortcutRejectEmptyCommand],
         "an empty command is reported");
    PASS([[GWShortcutTable entriesFromDictionary:nil rejections:NULL] count] == 0,
         "no table, no entries");
    PASS([[GWShortcutTable entriesFromDictionary:(NSDictionary *)@"x" rejections:NULL] count] == 0,
         "a table of the wrong kind gives no entries");

    NSArray *again = [GWShortcutTable entriesFromDictionary:table rejections:NULL];
    PASS(![GWShortcutTable entries:entries differFromEntries:again], "the same table is unchanged");
    NSArray *other = [GWShortcutTable
        entriesFromDictionary:@{ @"cmd+space" : @"/usr/bin/false", @"ctrl+cmd+t" : @"xterm" }
                   rejections:NULL];
    PASS([GWShortcutTable entries:entries differFromEntries:other], "another command is a change");
    NSArray *fewer = [GWShortcutTable entriesFromDictionary:@{ @"cmd+space" : @"/usr/bin/false" }
                                                 rejections:NULL];
    PASS([GWShortcutTable entries:other differFromEntries:fewer], "a missing pair is a change");
    NSArray *respelled = [GWShortcutTable entriesFromDictionary:@{
      @"command+space" : @"/usr/bin/false",
      @"cmd+ctrl+t" : @"xterm -e top"
    }
                                                     rejections:NULL];
    PASS(![GWShortcutTable entries:entries differFromEntries:respelled],
         "another spelling of the same pairs is no change");
    END_SET("S-SHELL-212 table")

    START_SET("S-SHELL-224 merged table and the pane's notice")
    NSDictionary *merged = GWShortcutMergeTables(@[
      @{ @"cmd+shift+3" : @"Screenshot -s", @"cmd+shift+5" : @"Screenshot" }, [NSNull null],
      @{ @"cmd+shift+5" : @"Screenshot -w", @"ctrl+cmd+t" : @"xterm" }
    ]);
    PASS([merged count] == 3, "the tables are merged");
    PASS([[merged objectForKey:@"cmd+shift+5"] isEqualToString:@"Screenshot -w"],
         "a later table overrides an earlier one");
    PASS([[merged objectForKey:@"cmd+shift+3"] isEqualToString:@"Screenshot -s"],
         "and the rest stays");
    PASS([GWShortcutMergeTables(nil) count] == 0, "no tables, no lines");
    NSArray *payload = @[
      @{
        @"key" : @"cmd+shift+4",
        @"command" : @"Screenshot -a",
        @"modifiers" : @"cmd+shift",
        @"keyStr" : @"4"
      },
      @{
        @"key" : @"volume_up",
        @"command" : @"amixer set Master 5%+",
        @"modifiers" : @"",
        @"keyStr" : @"volume_up"
      }
    ];
    NSDictionary *fromPayload = GWShortcutTableFromPayload(payload);
    PASS([fromPayload count] == 2 &&
             [[fromPayload objectForKey:@"volume_up"] isEqualToString:@"amixer set Master 5%+"],
         "the lines of the pane's notice are read as a table");
    PASS([GWShortcutTableFromPayload(@[]) count] == 0 && GWShortcutTableFromPayload(@[]) != nil,
         "an empty list is an empty table");
    PASS(GWShortcutTableFromPayload(nil) == nil &&
             GWShortcutTableFromPayload((NSArray *)@"x") == nil &&
             GWShortcutTableFromPayload(@[ @"x" ]) == nil,
         "a payload of the wrong kind is no table");
    END_SET("S-SHELL-224 merged table and the pane's notice")

    START_SET("S-SHELL-214 state machine")
    GWShortcutState *state = [[[GWShortcutState alloc] init] autorelease];
    PASS([state phase] == GWShortcutPhaseStopped, "it starts Stopped");
    PASS(![state suspend] && ![state resume] && ![state reconfigure] && ![state stop],
         "Stopped refuses suspend, resume, reconfigure and stop");
    PASS([state start] && [state phase] == GWShortcutPhaseRunning, "start makes it Running");
    PASS(![state start], "a second start is refused");
    PASS(![state resume], "Running cannot resume");
    PASS([state reconfigure] && [state phase] == GWShortcutPhaseRunning,
         "Running reconfigures and grabs");
    PASS([state suspend] && [state phase] == GWShortcutPhaseSuspended, "Running suspends");
    PASS(![state suspend], "Suspended cannot suspend again");
    PASS([state resume] && [state phase] == GWShortcutPhaseRunning, "Suspended resumes");
    [state suspend];
    PASS([state reconfigure] && [state phase] == GWShortcutPhaseRunning,
         "reconfiguration while Suspended grabs the new shortcuts (Q-B-0033)");
    [state suspend];
    PASS([state stop] && [state phase] == GWShortcutPhaseStopped, "Suspended stops");
    PASS([state start], "and starts again");
    END_SET("S-SHELL-214 state machine")

    START_SET("S-SHELL-215 command line")
    PASS([GWShortcutSplitCommandLine(@"xterm -e top") isEqual:(@[ @"xterm", @"-e", @"top" ])],
         "words split at blanks");
    PASS([GWShortcutSplitCommandLine(@"  a   b\t c ") isEqual:(@[ @"a", @"b", @"c" ])],
         "runs of blanks count once");
    PASS([GWShortcutSplitCommandLine(@"echo \"two words\" 'and  more'")
             isEqual:(@[ @"echo", @"two words", @"and  more" ])],
         "quotes keep blanks");
    PASS([GWShortcutSplitCommandLine(@"a\\ b \"c\\\"d\" 'e\\f'")
             isEqual:(@[ @"a b", @"c\"d", @"e\\f" ])],
         "a backslash escapes outside single quotes only");
    PASS([GWShortcutSplitCommandLine(@"a '' b") isEqual:(@[ @"a", @"", @"b" ])],
         "an empty quoted word is a word");
    PASS([GWShortcutSplitCommandLine(@"a$HOME `b`") isEqual:(@[ @"a$HOME", @"`b`" ])],
         "no shell expansion happens");
    PASS(GWShortcutSplitCommandLine(@"") == nil && GWShortcutSplitCommandLine(@"   ") == nil &&
             GWShortcutSplitCommandLine(nil) == nil,
         "nothing to run is nil");
    PASS(GWShortcutSplitCommandLine(@"a \"b") == nil && GWShortcutSplitCommandLine(@"a 'b") == nil,
         "an open quote is nil");
    PASS(GWShortcutSplitCommandLine(@"a\\") == nil, "a trailing backslash is nil");
    END_SET("S-SHELL-215 command line")

    START_SET("S-SHELL-216 program lookup")
    NSString *root = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"t_GlobalShortcuts-%d",
                                                                  (int)getpid()]];
    NSString *bin = [root stringByAppendingPathComponent:@"bin"];
    NSString *tool = [bin stringByAppendingPathComponent:@"quokka"];
    NSString *plain = [bin stringByAppendingPathComponent:@"notrun"];
    [[NSFileManager defaultManager] createDirectoryAtPath:bin
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    [@"#!/bin/sh\n" writeToFile:tool atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    chmod([tool fileSystemRepresentation], 0755);
    [@"x" writeToFile:plain atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    NSString *path = [NSString stringWithFormat:@"/nonexistent:%@", bin];
    PASS([GWShortcutResolveProgram(tool, @"") isEqualToString:tool], "an absolute path stays");
    PASS([GWShortcutResolveProgram(@"quokka", path) isEqualToString:tool],
         "a name is searched in the folders of PATH");
    PASS(GWShortcutResolveProgram(@"notrun", path) == nil,
         "a file that is not executable is no program");
    PASS(GWShortcutResolveProgram(@"missing", path) == nil, "an unknown name is nil");
    PASS(GWShortcutResolveProgram(@"/no/such/program", path) == nil,
         "a missing absolute path is nil");
    PASS(GWShortcutResolveProgram(@"quokka", nil) == nil, "no PATH, no search");
    PASS(GWShortcutResolveProgram(@"~/no-such-folder-t_GlobalShortcuts/x", path) == nil,
         "a tilde is expanded before the check");
    [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
    END_SET("S-SHELL-216 program lookup")
  }
  return 0;
}
