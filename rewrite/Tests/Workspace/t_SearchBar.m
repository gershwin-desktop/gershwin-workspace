/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The search bar of a viewer window (Search.md 1.1, 1.2): its parts, the
 * scope control, the criteria rows and what the count and the buttons say.
 * The controller is built in as it is; a stub host stands for the window. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWSearchController.h"
#import "Testing.h"
#import <objc/runtime.h>

/* What the controller takes from the rest of the application. */
void GWSaveSearchSpec(GWSearchSpec *spec, NSString *suggestedName) {}

@interface GWSearchController (Testing)
- (void)scopeChanged:(id)sender;
- (void)addRow:(id)sender;
- (void)removeRow:(id)sender;
- (void)controlTextDidChange:(NSNotification *)note;
@end

@interface BarHost : NSObject <GWSearchHost>
@property (nonatomic, copy) NSString *folder;
@property (nonatomic) NSUInteger changes;
@property (nonatomic) NSUInteger endRequests;
@end

@implementation BarHost
- (NSString *)searchFolderPath
{
  return _folder;
}
- (void)searchDidChange
{
  _changes++;
}
- (void)searchShouldEnd
{
  _endRequests++;
}
@end

static id FieldOf(id object, const char *name)
{
  Ivar ivar = class_getInstanceVariable([object class], name);
  return ivar != NULL ? object_getIvar(object, ivar) : nil;
}

static NSString *Quoted(NSString *text)
{
  return [NSString stringWithFormat:@"%C%@%C", (unichar)0x201C, text, (unichar)0x201D];
}

/* Runs the loop until the search is over and the count reads text, or a
 * deadline passes: a slow machine takes longer than any fixed pause. */
static void WaitForCount(NSTextField *count, NSButton *stop, NSString *text)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:15];
  while (([stop isEnabled] || ![[count stringValue] isEqualToString:text]) &&
         [deadline timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
}

/* The helper links the tree's frameworks, which are not installed while
 * the tests run.  A task gets the environment the process started with, so
 * a script in folder starts the helper with a library path naming them. */
static NSString *HelperWithTreeLibraries(NSString *helper, NSString *folder)
{
  NSString *tree = helper;
  for (int i = 0; i < 4; i++) {
    tree = [tree stringByDeletingLastPathComponent];
  }
  NSString *libraries = [NSString
      stringWithFormat:@"%@:%@",
                       [tree stringByAppendingPathComponent:@"Core/GWCore.framework/Versions/1"],
                       [tree stringByAppendingPathComponent:
                                 @"CoreServices/GWCoreServices.framework/Versions/1"]];
  NSString *script = [NSString
      stringWithFormat:@"#!/bin/sh\nLD_LIBRARY_PATH='%@'${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH} "
                       @"exec '%@' \"$@\"\n",
                       libraries, helper];
  NSString *path = [folder stringByAppendingPathComponent:@"searchtool"];
  [script writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  [[NSFileManager defaultManager] setAttributes:@{
    NSFilePosixPermissions : @0755
  }
                                   ofItemAtPath:path
                                          error:NULL];
  return path;
}

/* The helper the application ships, found beside the tests' build. */
static NSString *FindHelper(void)
{
  for (NSString *relative in @[
         @"../../Workspace/WorkspaceNext.app/Resources/searchtool",
         @"../../../Workspace/WorkspaceNext.app/Resources/searchtool",
         @"../../../../Workspace/WorkspaceNext.app/Resources/searchtool"
       ]) {
    NSString *path = [[[NSFileManager defaultManager] currentDirectoryPath]
        stringByAppendingPathComponent:relative];
    if ([[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
      return [path stringByStandardizingPath];
    }
  }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  if (!StartApplicationServer()) {
    printf("SKIP: no private X server\n");
    return 0;
  }
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-searchbar-%d-%lu", getpid(),
                                                                (unsigned long)random()]]
      stringByResolvingSymlinksInPath];
  NSString *docs = [root stringByAppendingPathComponent:@"Docs"];
  [files createDirectoryAtPath:docs withIntermediateDirectories:YES attributes:nil error:NULL];
  for (NSString *name in @[ @"alpha.txt", @"alphabet.txt", @"beta.txt" ]) {
    [[NSData dataWithBytes:"x" length:1] writeToFile:[docs stringByAppendingPathComponent:name]
                                          atomically:NO];
  }
  NSString *helper = FindHelper();
  if (helper != nil) {
    [GWMetadataQuery setHelperPath:HelperWithTreeLibraries(helper, root)];
  }

  BarHost *host = [[BarHost alloc] init];
  host.folder = docs;
  GWSearchController *search = [[GWSearchController alloc] initWithHost:host];
  [search beginInFolder:docs];
  NSView *bar = search.bar;

  START_SET("S-SRCH-010 the bar holds its parts")
  NSMutableArray *texts = [NSMutableArray array];
  for (NSView *view in [bar subviews]) {
    if ([view isKindOfClass:[NSTextField class]]) {
      [texts addObject:[(NSTextField *)view stringValue]];
    }
    else if ([view isKindOfClass:[NSButton class]]) {
      [texts addObject:[(NSButton *)view title]];
    }
  }
  PASS([texts containsObject:@"Search:"], "the label");
  PASS([texts containsObject:@"Stop"] && [texts containsObject:@"Save"] &&
           [texts containsObject:@"+"],
       "Stop, Save and the add button");
  PASS(FieldOf(search, "_scope") != nil && FieldOf(search, "_match") != nil &&
           FieldOf(search, "_spinner") != nil && FieldOf(search, "_count") != nil,
       "the scope and match controls, the progress indicator and the count");
  PASS(NSHeight([bar frame]) == search.barHeight, "the bar is as tall as its rows");
  CGFloat bare = search.barHeight;
  [search addRow:nil];
  PASS(search.barHeight > bare && NSHeight([bar frame]) == search.barHeight,
       "the bar grows with a row and the frame follows");
  END_SET("S-SRCH-010 the bar holds its parts")

  START_SET("S-SRCH-010 the bar follows the window's width")
  /* The window sets the bar's frame on every resize (S-VIEW-317); the
   * toolkit's -setFrame: does not go through -setFrameSize:. */
  NSView *add = FieldOf(search, "_add");
  [bar setFrame:NSMakeRect(0, 0, 900, NSHeight([bar frame]))];
  CGFloat wide = NSMaxX([add frame]);
  [bar setFrame:NSMakeRect(0, 0, 700, NSHeight([bar frame]))];
  PASS(NSMaxX([add frame]) == wide - 200,
       "the add button keeps to the right edge when the window narrows the bar (%g, %g)", wide,
       NSMaxX([add frame]));
  END_SET("S-SRCH-010 the bar follows the window's width")

  START_SET("S-SRCH-013 criteria rows")
  [search end];
  [search beginInFolder:docs];
  NSArray *table = [[GWSearchCriterion allCriteria] valueForKey:@"identifier"];
  NSMutableArray *offered = [NSMutableArray array];
  NSUInteger guard = 0;
  while ([(NSButton *)FieldOf(search, "_add") isEnabled] && guard++ < 40) {
    [search addRow:nil];
  }
  GWSearchSpec *spec = FieldOf(search, "_spec");
  for (GWSearchRow *row in spec.rows) {
    [offered addObject:row.criterion];
  }
  PASS([offered isEqual:table], "each add takes the first criterion not yet used, in table order");
  PASS(![(NSButton *)FieldOf(search, "_add") isEnabled],
       "the add button is disabled when all criteria are in use");
  [search addRow:nil];
  PASS([[(GWSearchSpec *)FieldOf(search, "_spec") rows] count] == [table count],
       "no criterion is used by two rows");
  NSButton *remove = [[NSButton alloc] init];
  while ([[(GWSearchSpec *)FieldOf(search, "_spec") rows] count] > 0) {
    [remove setTag:0];
    [search removeRow:remove];
  }
  PASS(search.bar != nil && FieldOf(search, "_scope") != nil && search.barHeight > 0,
       "removing the last row leaves the scope row alone");
  PASS([(NSButton *)FieldOf(search, "_add") isEnabled], "and the add button is back");
  END_SET("S-SRCH-013 criteria rows")

  START_SET("S-SRCH-011 the scope control")
  NSSegmentedControl *scope = FieldOf(search, "_scope");
  PASS([scope segmentCount] == 2 && [[scope labelForSegment:0] isEqual:@"This Computer"],
       "two segments, This Computer first");
  PASS([[scope labelForSegment:1] isEqual:Quoted(@"Docs")],
       "the second shows the folder's name in curly quotes");
  NSString *expected = [NSString stringWithFormat:@"Searching %@", Quoted(@"Docs")];
  PASS_EQUAL(search.windowTitle, expected, "the title names the folder");
  [scope setSelectedSegment:0];
  [search scopeChanged:scope];
  GWSearchSpec *shown = FieldOf(search, "_spec");
  PASS([shown.scope isEqual:GWSearchScopeComputer] &&
           [search.windowTitle isEqual:@"Searching This Computer"],
       "choosing the computer restarts at once and updates the title");
  [scope setSelectedSegment:1];
  [search scopeChanged:scope];
  shown = FieldOf(search, "_spec");
  PASS([shown.scope isEqual:docs], "the folder was kept, so switching back finds it again");
  END_SET("S-SRCH-011 the scope control")

  [search addBarField];
  NSTextField *field = search.barField;
  START_SET("S-SRCH-004 the field is read from the field itself")
  PASS(field != nil, "a window without a toolbar gets a field in the bar");
  [field setStringValue:@"alp"];
  /* The notice carries a field editor that lags behind what was typed. */
  NSTextView *lagging = [[NSTextView alloc] initWithFrame:NSZeroRect];
  [lagging setString:@"al"];
  [search
      controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification
                                                         object:field
                                                       userInfo:@{ @"NSFieldEditor" : lagging }]];
  PASS_EQUAL(search.specText, @"alp", "the text comes from the field, not from the notice");
  END_SET("S-SRCH-004 the field is read from the field itself")

  START_SET("S-SRCH-015 count, Stop and Save")
  NSTextField *count = FieldOf(search, "_count");
  NSButton *stop = FieldOf(search, "_stop");
  NSButton *save = FieldOf(search, "_save");
  if (helper == nil) {
    SKIP("the search helper is not built")
  }
  WaitForCount(count, stop, @"2 items");
  PASS_EQUAL([count stringValue], @"2 items", "the count reads N items");
  PASS(![stop isEnabled], "Stop is disabled when the search is over");
  PASS([save isEnabled], "Save is enabled for a query a saved search can hold");
  [field setStringValue:@"beta"];
  [search fieldTextChanged:@"beta"];
  WaitForCount(count, stop, @"1 item");
  PASS_EQUAL([count stringValue], @"1 item", "one result reads 1 item");
  [search fieldTextChanged:@""];
  PASS(host.endRequests == 1, "emptying a plain text search asks the window to leave it");
  END_SET("S-SRCH-015 count, Stop and Save")

  [search end];
  [files removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
