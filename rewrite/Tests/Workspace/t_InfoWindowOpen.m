/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* How Info windows open: one per item up to ten and a summary beyond that,
 * an item with a window gets that window and no second one (S-INSP-001),
 * the window's title and make (S-INSP-002) and that it comes up with
 * nothing chosen (S-INSP-004); the live Inspector that follows the
 * selection when its setting is on (S-INSP-501, S-INSP-502). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWInspector.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

extern NSMutableArray *GWStubAsked(void);

/* The lock helper's command replaced by a shell that ends as told, so the
 * test sees what the user is told for each end (S-INSP-205). */
@interface ScriptedLock : GWInspector
@property (nonatomic, copy) NSString *script;
@end

@implementation ScriptedLock
@synthesize script;
- (NSArray *)lockCommandForLocked:(BOOL)locked path:(NSString *)path
{
  return @[ @"/bin/sh", @"-c", script ];
}
@end

/* Sets the lock of the first window's item through the helper and waits
 * for its end; what the user was told, or nil. */
static NSDictionary *LockTold(ScriptedLock *inspector)
{
  NSWindow *window = [[inspector infoWindows] objectAtIndex:0];
  [GWStubAsked() removeAllObjects];
  [inspector infoWindow:[window windowController]
              setLocked:YES
                 ofPath:[[window windowController] valueForKey:@"path"]];
  NSDate *giveUp = [NSDate dateWithTimeIntervalSinceNow:10];
  while ([[inspector valueForKey:@"_lockRequests"] count] > 0 &&
         [giveUp timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  return [GWStubAsked() lastObject];
}

/* The index of the item of menu that sends showInspector:, or -1. */
static NSInteger ShowInspectorIndex(NSMenu *menu)
{
  for (NSInteger i = 0; i < [menu numberOfItems]; i++) {
    if (sel_isEqual([[menu itemAtIndex:i] action], @selector(showInspector:))) {
      return i;
    }
  }
  return -1;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwinfoopen-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  root = [root stringByResolvingSymlinksInPath];
  NSMutableArray *paths = [NSMutableArray array];
  for (int i = 0; i < 11; i++) {
    NSString *path =
        [root stringByAppendingPathComponent:[NSString stringWithFormat:@"f%02d.txt", i]];
    [[NSMutableData dataWithLength:3] writeToFile:path atomically:NO];
    [paths addObject:path];
  }
  GWInspector *inspector = nil;
  NSArray *windows = nil;

  START_SET("S-INSP-001 one Info window per item, the same window again, a summary beyond ten")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  inspector = [[[GWInspector alloc] init] autorelease];
  [inspector showInfoForPaths:[paths subarrayWithRange:NSMakeRange(0, 3)]];
  windows = [[[inspector infoWindows] copy] autorelease];
  PASS([windows count] == 3, "three items open three windows");
  [inspector showInfoForPaths:[paths subarrayWithRange:NSMakeRange(1, 2)]];
  PASS_EQUAL([inspector infoWindows], windows, "an item with a window gets that one, not a second");
  [inspector showInfoForPaths:[paths subarrayWithRange:NSMakeRange(0, 10)]];
  PASS([[inspector infoWindows] count] == 10, "ten items open ten windows");
  GWInspector *many = [[[GWInspector alloc] init] autorelease];
  [many showInfoForPaths:paths];
  PASS([[many infoWindows] count] == 0, "eleven items open the summary and no Info windows");
  END_SET("S-INSP-001 one Info window per item, the same window again, a summary beyond ten")

  START_SET("S-INSP-002 S-INSP-004 the window's title and make, and nothing chosen")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWInspector *single = [[[GWInspector alloc] init] autorelease];
  [single showInfoForPaths:@[ [paths objectAtIndex:0] ]];
  NSWindow *window = [[single infoWindows] objectAtIndex:0];
  PASS_EQUAL([window title], @"f00.txt Info", "the title is the shown name and Info");
  NSUInteger mask = [window styleMask];
  PASS((mask & NSTitledWindowMask) && (mask & NSClosableWindowMask) &&
           (mask & NSMiniaturizableWindowMask) && !(mask & NSResizableWindowMask),
       "titled, closable and miniaturizable, not resizable");
  PASS(NSWidth([[window contentView] frame]) == 300, "300 wide");
  PASS(![window isKindOfClass:[NSPanel class]] || ![(NSPanel *)window isFloatingPanel],
       "it does not float");
  PASS([window initialFirstResponder] == [window contentView],
       "the first responder is the plain content view, no field or icon");
  PASS(![[window firstResponder] isKindOfClass:[NSTextView class]], "no field is being edited");
  END_SET("S-INSP-002 S-INSP-004 the window's title and make, and nothing chosen")

  START_SET("S-INSP-002 a folder's window does not change size when its count finishes")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  /* The window comes up with "Calculating..." in the Size row and the
   * count fills it in a moment later.  A window that then grows has been
   * resized right after it was mapped, which the window manager's
   * compositor can show as a stretched copy of the old picture until the
   * next click.  The size row has room for the finished text from the
   * start. */
  NSString *folder = [root stringByAppendingPathComponent:@"counted"];
  [[NSFileManager defaultManager] createDirectoryAtPath:folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [[NSMutableData dataWithLength:5000] writeToFile:[folder stringByAppendingPathComponent:@"inside"]
                                        atomically:NO];
  GWInspector *counting = [[[GWInspector alloc] init] autorelease];
  [counting showInfoForPaths:@[ folder ]];
  NSWindow *countWindow = [[counting infoWindows] objectAtIndex:0];
  id countController = [countWindow windowController];
  NSRect before = [countWindow frame];
  NSDate *giveUp = [NSDate dateWithTimeIntervalSinceNow:10];
  while ([countController valueForKey:@"_folderSize"] == nil && [giveUp timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  PASS([countController valueForKey:@"_folderSize"] != nil, "the count finished");
  PASS(NSEqualRects(before, [countWindow frame]),
       "the window has the size it had before the count, and the same place");
  END_SET("S-INSP-002 a folder's window does not change size when its count finishes")

  START_SET("S-INSP-202 Return in the Name field goes through the rename checks")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  /* The Name section is closed the first time; the volatile domain keeps
   * the setting out of the user's own defaults file. */
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults removeVolatileDomainForName:NSArgumentDomain];
  [defaults setVolatileDomain:@{
    GWInfoWindowOpenSectionsKey : @[ @"General", @"Name & Extension" ]
  }
                      forName:NSArgumentDomain];
  GWInspector *renamer = [[[GWInspector alloc] init] autorelease];
  NSString *taken = [paths objectAtIndex:1];
  [renamer showInfoForPaths:@[ [paths objectAtIndex:0] ]];
  NSWindow *renameWindow = [[renamer infoWindows] objectAtIndex:0];
  NSTextField *field = [[renameWindow windowController] valueForKey:@"_nameField"];
  PASS(field != nil && [field isEditable], "the Name field takes a name");
  [GWStubAsked() removeAllObjects];
  [field setStringValue:@"f01.txt"];
  [[renameWindow windowController] performSelector:@selector(rename:) withObject:field];
  PASS([GWStubAsked() count] == 1 &&
           [[[GWStubAsked() lastObject] objectForKey:@"text"] rangeOfString:@"already taken"]
                   .location != NSNotFound,
       "a name already taken is refused with the rename's own sentence");
  PASS_EQUAL([field stringValue], @"f00.txt", "and the field shows the real name again");
  PASS([[NSFileManager defaultManager] fileExistsAtPath:taken] &&
           [[NSFileManager defaultManager] fileExistsAtPath:[paths objectAtIndex:0]],
       "nothing was renamed");
  [field setStringValue:@"bad/name"];
  [GWStubAsked() removeAllObjects];
  [[renameWindow windowController] performSelector:@selector(rename:) withObject:field];
  PASS([GWStubAsked() count] == 1, "a name that cannot be used is refused too");
  END_SET("S-INSP-202 Return in the Name field goes through the rename checks")

  START_SET("S-INSP-205 the lock helper runs as the administrator, and its end is told")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  /* The command is the administrator command of the operations, with its
   * library folders, so the helper starts where the application could. */
  GWInspector *plain = [[[GWInspector alloc] init] autorelease];
  NSString *binary = [[NSBundle mainBundle] executablePath];
  NSArray *arguments = @[ @"--set-locked", @"1", [paths objectAtIndex:0] ];
  PASS_EQUAL([plain lockCommandForLocked:YES path:[paths objectAtIndex:0]],
             GWAdministratorCommandWithArguments(binary, arguments),
             "the lock helper is started as the administrator side is");
  ScriptedLock *locker = [[[ScriptedLock alloc] init] autorelease];
  [locker showInfoForPaths:@[ [paths objectAtIndex:0] ]];
  locker.script = @"exit 0";
  PASS(LockTold(locker) == nil, "a helper that did it tells nothing");
  locker.script = @"echo 'sudo: a password is required' >&2; exit 1";
  PASS(LockTold(locker) == nil,
       "a refused password tells nothing more: the password prompt said so (S-OPS-013)");
  locker.script = @"echo 'helper: error while loading shared libraries' >&2; exit 127";
  PASS_EQUAL([LockTold(locker) objectForKey:@"text"],
             @"helper: error while loading shared libraries",
             "a helper that could not start is told with what it wrote");
  locker.script = @"echo 'noise' >&2; exit 2";
  PASS_EQUAL([LockTold(locker) objectForKey:@"text"], @"The change could not be made.",
             "a helper that ran and failed is told that the change could not be made");
  END_SET("S-INSP-205 the lock helper runs as the administrator, and its end is told")

  START_SET("S-INSP-501 S-INSP-502 the live Inspector")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSUserDefaults *settings = [NSUserDefaults standardUserDefaults];
  [settings removeVolatileDomainForName:NSArgumentDomain];
  NSMenu *file = [[[NSMenu alloc] initWithTitle:@"File"] autorelease];
  [file addItemWithTitle:@"Get Info" action:@selector(getInfo:) keyEquivalent:@"i"];
  [file addItemWithTitle:@"Get Summary Info"
                  action:NSSelectorFromString(@"getSummaryInfo:")
           keyEquivalent:@"i"];
  [file addItemWithTitle:@"Compress" action:NULL keyEquivalent:@""];
  GWInspector *live = [[[GWInspector alloc] init] autorelease];
  /* The arrays are kept: a __block variable does not retain what it holds. */
  __block NSArray *selection = [@[ [paths objectAtIndex:0] ] retain];
  live.selectionSource = ^NSArray * {
    return selection;
  };
  [live attachToFileMenu:file];
  PASS(ShowInspectorIndex(file) < 0,
       "off by default: there is no Show Inspector command, as in the old application");
  [live showInspector:nil];
  PASS([live liveInspectorWindow] == nil, "and nothing follows the selection");

  [settings setVolatileDomain:@{GWLiveInspectorKey : @YES} forName:NSArgumentDomain];
  [[NSNotificationCenter defaultCenter] postNotificationName:GWSettingsDidChangeNotification
                                                      object:nil
                                                    userInfo:@{
                                                      GWSettingsGroupKey : @"Icons",
                                                      GWSettingsKeyKey : GWLiveInspectorKey
                                                    }];
  NSInteger index = ShowInspectorIndex(file);
  NSMenuItem *show = index >= 0 ? (NSMenuItem *)[file itemAtIndex:index] : nil;
  PASS(index == 2, "turned on, File > Show Inspector follows Get Summary Info at once");
  PASS_EQUAL([show keyEquivalent], @"i", "its key is I");
  PASS(([show keyEquivalentModifierMask] &
        (NSCommandKeyMask | NSAlternateKeyMask | NSControlKeyMask | NSShiftKeyMask)) ==
           (NSCommandKeyMask | NSAlternateKeyMask),
       "with Option and Command");

  [live showInspector:nil];
  NSWindow *first = [live liveInspectorWindow];
  PASS_EQUAL([first title], @"f00.txt Info", "Show Inspector shows the selected item's Info");
  PASS([first isVisible] && ![first isKeyWindow],
       "in front, while the keys stay with the window of the selection");
  PASS([[live infoWindows] count] == 0, "it is not one of the Get Info windows");
  selection = [@[ [paths objectAtIndex:1] ] retain];
  [live followSelection];
  PASS([live liveInspectorWindow] == first && [[first title] isEqualToString:@"f01.txt Info"],
       "another selected item is shown in the same window");
  NSPoint topLeft = NSMakePoint(NSMinX([first frame]), NSMaxY([first frame]));
  selection = [@[ [paths objectAtIndex:0], [paths objectAtIndex:1] ] retain];
  [live followSelection];
  NSWindow *several = [live liveInspectorWindow];
  PASS_EQUAL([several title], @"Summary Info", "several items are summed up");
  PASS([several isVisible] && ![first isVisible], "in place of the item's window, not beside it");
  PASS(NSMinX([several frame]) == topLeft.x && NSMaxY([several frame]) == topLeft.y,
       "with the same top left corner");
  selection = [@[ [paths objectAtIndex:2] ] retain];
  [live followSelection];
  NSWindow *again = [live liveInspectorWindow];
  PASS([[again title] isEqualToString:@"f02.txt Info"] && [again isVisible] && ![several isVisible],
       "one item again shows its Info");
  PASS(NSMinX([again frame]) == topLeft.x && NSMaxY([again frame]) == topLeft.y,
       "in the same place");

  [live showInspector:nil];
  PASS([live liveInspectorWindow] == nil && ![again isVisible],
       "Show Inspector while it is open closes it");
  [live showInspector:nil];
  [[live liveInspectorWindow] performClose:nil];
  selection = [@[ [paths objectAtIndex:3] ] retain];
  [live followSelection];
  PASS([live liveInspectorWindow] == nil, "closed by the user, it stays closed");

  [live showInspector:nil];
  NSWindow *open = [live liveInspectorWindow];
  [settings removeVolatileDomainForName:NSArgumentDomain];
  [settings setVolatileDomain:@{GWLiveInspectorKey : @NO} forName:NSArgumentDomain];
  [[NSNotificationCenter defaultCenter] postNotificationName:GWSettingsDidChangeNotification
                                                      object:nil
                                                    userInfo:@{
                                                      GWSettingsGroupKey : @"Icons",
                                                      GWSettingsKeyKey : GWLiveInspectorKey
                                                    }];
  PASS(open != nil && ![open isVisible] && [live liveInspectorWindow] == nil,
       "turned off, the open Inspector closes at once");
  PASS(ShowInspectorIndex(file) < 0, "and the command is gone");
  [settings removeVolatileDomainForName:NSArgumentDomain];
  END_SET("S-INSP-501 S-INSP-502 the live Inspector")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool drain];
  return 0;
}
