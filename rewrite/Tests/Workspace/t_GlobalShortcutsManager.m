/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The manager of the global shortcuts over a grabber that records its
 * calls: start, stop, suspend and resume, reload on a change, a combination
 * another client holds, the lock keys and the command that runs
 * (S-SHELL-217 to S-SHELL-220; Q-B-0032, Q-B-0033, Q-B-0034, Q-B-0074). */

#import "GWGlobalShortcuts.h"
#import "Testing.h"

@interface FakeGrabber : NSObject <GWKeyGrabbing> {
@public
  BOOL available;
  NSMutableArray *grabbed; /* canonical spellings now grabbed */
  NSMutableSet *held;      /* spellings another client holds */
  NSUInteger releases;
  void (^handler)(NSString *, GWKeyModifiers);
}
- (NSString *)spellingOfKey:(NSString *)key modifiers:(GWKeyModifiers)modifiers;
@end

@implementation FakeGrabber
- (instancetype)init
{
  self = [super init];
  available = YES;
  grabbed = [[NSMutableArray alloc] init];
  held = [[NSMutableSet alloc] init];
  return self;
}
- (void)dealloc
{
  [grabbed release];
  [held release];
  [handler release];
  [super dealloc];
}
- (NSString *)spellingOfKey:(NSString *)key modifiers:(GWKeyModifiers)modifiers
{
  NSString *sample = [NSString
      stringWithFormat:@"%@%@%@%@%@%@", (modifiers & GWKeyModifierControl) ? @"ctrl+" : @"",
                       (modifiers & GWKeyModifierShift) ? @"shift+" : @"",
                       (modifiers & GWKeyModifierOption) ? @"option+" : @"",
                       (modifiers & GWKeyModifierCommand) ? @"cmd+" : @"",
                       (modifiers & GWKeyModifierSuper) ? @"super+" : @"", key];
  return sample;
}
- (BOOL)keyGrabsAvailable
{
  return available;
}
- (BOOL)grabKey:(NSString *)keyName modifiers:(GWKeyModifiers)modifiers
{
  NSString *spelling = [self spellingOfKey:keyName modifiers:modifiers];
  if ([held containsObject:spelling]) {
    return NO;
  }
  [grabbed addObject:spelling];
  return YES;
}
- (void)releaseKeyGrabs
{
  releases++;
  [grabbed removeAllObjects];
}
- (void)setKeyHandler:(void (^)(NSString *, GWKeyModifiers))block
{
  [handler release];
  handler = [block copy];
}
@end

int main(void)
{
  @autoreleasepool {
    START_SET("S-SHELL-217 start and stop")
    FakeGrabber *grabber = [[[FakeGrabber alloc] init] autorelease];
    GWGlobalShortcuts *shortcuts =
        [[[GWGlobalShortcuts alloc] initWithGrabber:grabber] autorelease];
    shortcuts.tableProvider = ^NSDictionary * {
      return @{
        @"cmd+space" : @"/bin/true",
        @"Command+Space" : @"/bin/false",
        @"ctrl+cmd+t" : @"x -y"
      };
    };
    PASS([shortcuts phase] == GWShortcutPhaseStopped, "it starts Stopped");
    PASS([grabber->grabbed count] == 0, "Stopped holds no grabs");
    PASS([shortcuts start] && [shortcuts phase] == GWShortcutPhaseRunning, "start runs");
    PASS([grabber->grabbed count] == 2,
         "one grab per combination, two spellings of one count once");
    PASS([grabber->grabbed containsObject:@"cmd+space"] &&
             [grabber->grabbed containsObject:@"ctrl+cmd+t"],
         "Alt is grabbed as the Command modifier");
    PASS([[shortcuts rejections] count] == 1, "the second spelling is reported");
    PASS(grabber->handler != nil, "the grabber has the key handler");
    PASS(![shortcuts start], "a second start does nothing");
    [shortcuts stop];
    PASS([shortcuts phase] == GWShortcutPhaseStopped && [grabber->grabbed count] == 0,
         "stop releases every grab");
    [shortcuts stop];

    FakeGrabber *none = [[[FakeGrabber alloc] init] autorelease];
    none->available = NO;
    GWGlobalShortcuts *blind = [[[GWGlobalShortcuts alloc] initWithGrabber:none] autorelease];
    blind.tableProvider = shortcuts.tableProvider;
    PASS(![blind start] && [blind phase] == GWShortcutPhaseStopped,
         "without a window system start fails and the state stays Stopped (Q-B-0033)");
    END_SET("S-SHELL-217 start and stop")

    START_SET("S-SHELL-218 suspend and resume")
    FakeGrabber *grabber = [[[FakeGrabber alloc] init] autorelease];
    GWGlobalShortcuts *shortcuts =
        [[[GWGlobalShortcuts alloc] initWithGrabber:grabber] autorelease];
    shortcuts.tableProvider = ^NSDictionary * {
      return @{ @"cmd+w" : @"/bin/true" };
    };
    PASS(![shortcuts suspend], "a Stopped manager cannot suspend");
    [shortcuts start];
    PASS([shortcuts suspend] && [shortcuts phase] == GWShortcutPhaseSuspended, "Running suspends");
    PASS([grabber->grabbed count] == 0, "Suspended releases the grabs");
    PASS(grabber->handler != nil, "and keeps the connection");
    PASS(![shortcuts suspend], "twice does nothing");
    PASS([shortcuts resume] && [shortcuts phase] == GWShortcutPhaseRunning, "Suspended resumes");
    PASS([grabber->grabbed isEqual:@[ @"cmd+w" ]], "resume grabs again");
    PASS(![shortcuts resume], "Running cannot resume");
    END_SET("S-SHELL-218 suspend and resume")

    START_SET("S-SHELL-219 reload")
    FakeGrabber *grabber = [[[FakeGrabber alloc] init] autorelease];
    GWGlobalShortcuts *shortcuts =
        [[[GWGlobalShortcuts alloc] initWithGrabber:grabber] autorelease];
    __block NSDictionary *table = @{ @"cmd+w" : @"/bin/true" };
    shortcuts.tableProvider = ^NSDictionary * {
      return table;
    };
    [shortcuts reload];
    PASS([grabber->grabbed count] == 0 && grabber->releases == 0,
         "a Stopped manager grabs nothing");
    [shortcuts start];
    NSUInteger before = grabber->releases;
    [shortcuts reload];
    PASS(grabber->releases == before, "an unchanged table leaves the grabs alone");
    table = @{ @"cmd+w" : @"/bin/true", @"cmd+shift+q" : @"/bin/false" };
    [shortcuts reload];
    PASS([grabber->grabbed count] == 2, "a new pair is grabbed");
    table = @{ @"cmd+w" : @"/bin/echo" };
    [shortcuts reload];
    PASS([grabber->grabbed isEqual:@[ @"cmd+w" ]], "a removed pair is released");
    [shortcuts suspend];
    table = @{ @"cmd+e" : @"/bin/echo" };
    [shortcuts reload];
    PASS([shortcuts phase] == GWShortcutPhaseRunning && [grabber->grabbed isEqual:@[ @"cmd+e" ]],
         "reconfiguring while Suspended grabs the new shortcuts (Q-B-0033)");
    END_SET("S-SHELL-219 reload")

    START_SET("S-SHELL-224 the pane's notices")
    FakeGrabber *grabber = [[[FakeGrabber alloc] init] autorelease];
    GWGlobalShortcuts *shortcuts =
        [[[GWGlobalShortcuts alloc] initWithGrabber:grabber] autorelease];
    __block NSUInteger reads = 0;
    shortcuts.tableProvider = ^NSDictionary * {
      reads++;
      return @{ @"cmd+shift+3" : @"Screenshot -s", @"volume_up" : @"amixer set Master 5%+" };
    };
    [shortcuts start];
    PASS([grabber->grabbed containsObject:@"shift+cmd+3"] &&
             [grabber->grabbed containsObject:@"xf86audioraisevolume"],
         "a combination without a modifier is grabbed as it is");
    reads = 0;

    [shortcuts temporaryDisable:nil];
    PASS([shortcuts phase] == GWShortcutPhaseSuspended && [grabber->grabbed count] == 0,
         "the pane's recording notice suspends the manager");
    [shortcuts reEnable:nil];
    PASS([shortcuts phase] == GWShortcutPhaseRunning && [grabber->grabbed count] == 2,
         "the re-enable notice resumes it");
    [shortcuts reEnable:nil];
    PASS([shortcuts phase] == GWShortcutPhaseRunning, "a second re-enable changes nothing");

    NSNotification *changed = [NSNotification
        notificationWithName:GWGlobalShortcutsChangedNotice
                      object:@"GlobalShortcuts"
                    userInfo:@{
                      @"shortcutCount" : @1,
                      @"shortcuts" : @[ @{ @"key" : @"ctrl+cmd+q", @"command" : @"/bin/true" } ]
                    }];
    [shortcuts configurationChanged:changed];
    PASS(reads == 0, "the table of the notice is used without reading the defaults again");
    PASS([grabber->grabbed isEqual:@[ @"ctrl+cmd+q" ]], "and its combinations are grabbed");
    [shortcuts
        configurationChanged:[NSNotification notificationWithName:GWGlobalShortcutsChangedNotice
                                                           object:@"GlobalShortcuts"
                                                         userInfo:nil]];
    PASS(reads == 1, "a notice without a table makes the manager read the defaults");
    [shortcuts temporaryDisable:nil];
    [shortcuts configurationChanged:changed];
    PASS([shortcuts phase] == GWShortcutPhaseRunning &&
             [grabber->grabbed isEqual:@[ @"ctrl+cmd+q" ]],
         "a change while recording grabs the new table and runs (Q-B-0033)");
    PASS(
        [GWGlobalShortcutsChangedNotice isEqualToString:@"GSGlobalShortcutsConfigurationChanged"] &&
            [GWGlobalShortcutsDisableNotice isEqualToString:@"GSGlobalShortcutsTemporaryDisable"] &&
            [GWGlobalShortcutsEnableNotice isEqualToString:@"GSGlobalShortcutsReEnable"],
        "the names of the notices are the pane's");
    END_SET("S-SHELL-224 the pane's notices")

    START_SET("S-SHELL-224 the user's domain")
    /* The default table is what the user recorded, read from the disk: a
     * line written by another process (the pane, the defaults tool) is
     * grabbed at the start and after a reload. */
    NSUserDefaults *shared = [NSUserDefaults standardUserDefaults];
    NSDictionary *saved =
        [[[shared persistentDomainForName:GWGlobalShortcutsDomain] copy] autorelease];
    [shared setPersistentDomain:@{ @"ctrl+shift+F11" : @"/bin/true" }
                        forName:GWGlobalShortcutsDomain];
    [shared synchronize];
    FakeGrabber *grabber = [[[FakeGrabber alloc] init] autorelease];
    GWGlobalShortcuts *shortcuts =
        [[[GWGlobalShortcuts alloc] initWithGrabber:grabber] autorelease];
    [shortcuts start];
    PASS([grabber->grabbed containsObject:@"ctrl+shift+f11"],
         "a line of the user's domain is grabbed at the start");
    NSTask *tool = [NSTask launchedTaskWithLaunchPath:@"/bin/sh"
                                            arguments:@[
                                              @"-c", @"sleep 1; defaults write GlobalShortcuts "
                                                     @"ctrl+shift+F12 /bin/true"
                                            ]];
    [tool waitUntilExit];
    [shortcuts reload];
    PASS([grabber->grabbed containsObject:@"ctrl+shift+f12"],
         "a line another process wrote is grabbed after a reload");
    [shortcuts stop];
    if (saved != nil) {
      [shared setPersistentDomain:saved forName:GWGlobalShortcutsDomain];
    }
    else {
      [shared removePersistentDomainForName:GWGlobalShortcutsDomain];
    }
    [shared synchronize];
    END_SET("S-SHELL-224 the user's domain")

    START_SET("S-SHELL-220 pressed keys")
    FakeGrabber *grabber = [[[FakeGrabber alloc] init] autorelease];
    GWGlobalShortcuts *shortcuts =
        [[[GWGlobalShortcuts alloc] initWithGrabber:grabber] autorelease];
    NSMutableArray *ran = [NSMutableArray array];
    shortcuts.tableProvider = ^NSDictionary * {
      return @{
        @"cmd+space" : @"xterm -e 'top -b'",
        @"ctrl+cmd+t" : @"\"unterminated",
        @"cmd+shift+r" : @"/bin/echo"
      };
    };
    shortcuts.runner = ^(NSArray *words) {
      [ran addObject:words];
    };
    [grabber->held addObject:@"shift+cmd+r"];
    [shortcuts start];
    PASS([grabber->grabbed count] == 2, "a combination another client holds is not grabbed");
    BOOL reported = NO;
    for (GWShortcutRejection *rejection in [shortcuts rejections]) {
      reported |= [[rejection reason] isEqualToString:GWShortcutRejectInUse];
    }
    PASS(reported, "and is reported as in use");

    grabber->handler(@"space", GWKeyModifierCommand);
    PASS([ran count] == 1 && [[ran objectAtIndex:0] isEqual:(@[ @"xterm", @"-e", @"top -b" ])],
         "the pressed combination runs its command as words, without a shell");
    grabber->handler(@"space", GWKeyModifierCommand | GWKeyModifierShift);
    grabber->handler(@"x", GWKeyModifierCommand);
    PASS([ran count] == 1, "another combination runs nothing");
    grabber->handler(@"t", GWKeyModifierCommand | GWKeyModifierControl);
    PASS([ran count] == 1, "a command that cannot be split runs nothing");
    [shortcuts suspend];
    [shortcuts handleKey:@"space" modifiers:GWKeyModifierCommand];
    PASS([ran count] == 1, "a Suspended manager runs nothing");
    [shortcuts resume];
    [shortcuts stop];
    [shortcuts handleKey:@"space" modifiers:GWKeyModifierCommand];
    PASS([ran count] == 1, "a Stopped manager runs nothing");
    END_SET("S-SHELL-220 pressed keys")
  }
  return 0;
}
