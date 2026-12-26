/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFilePanels.h"
#import "GWLocalization.h"
#import "GWPanelMetrics.h"

#import <GNUstepGUI/GSTheme.h>
#import <GWPlatform/GWFileChooserPortal.h>
#import <GWPlatform/GWWindowServer.h>

/* What runModalForDirectory:file: does before it shows the panel: loads
 * the folder and puts the name in the name field.  A panel shown without a
 * modal loop needs it too. */
@interface NSSavePanel (GWFilePanelSetup)
- (void)_setupForDirectory:(NSString *)path file:(NSString *)name;
@end

/* One request and its panel, from the request to the reply. */
@interface GWFilePanelSession : NSObject
@property (nonatomic, readonly) NSDictionary *request;
@property (nonatomic, readonly) NSSavePanel *panel;
- (instancetype)initWithRequest:(NSDictionary *)request
                         finish:(void (^)(NSDictionary *reply))finish
                        onClose:(void (^)(GWFilePanelSession *session))onClose;
- (void)show;
- (void)dismiss;
@end

@implementation GWFilePanelSession {
  void (^_finish)(NSDictionary *);
  void (^_onClose)(GWFilePanelSession *);
  NSPopUpButton *_filterPopUp;
  /* Choice ID -> NSPopUpButton or NSButton. */
  NSMutableDictionary *_choiceControls;
  /* OK was pressed and the panel let the names through. */
  BOOL _accepted;
  BOOL _finished;
}

- (instancetype)initWithRequest:(NSDictionary *)request
                         finish:(void (^)(NSDictionary *))finish
                        onClose:(void (^)(GWFilePanelSession *))onClose
{
  self = [super init];
  if (self != nil) {
    _request = request;
    _finish = [finish copy];
    _onClose = [onClose copy];
    _choiceControls = [NSMutableDictionary dictionary];
    [self makePanel];
  }
  return self;
}

- (NSString *)mode
{
  return [_request objectForKey:@"Mode"];
}

/* Makes _panel.  A panel of its own for every request: the shared panel of the toolkit
 * can show one request at a time.  The theme picks the class, as it does
 * for the shared panel. */
- (void)makePanel
{
  NSString *mode = [self mode];
  NSString *title = [_request objectForKey:@"Title"];
  NSString *prompt = [_request objectForKey:@"Prompt"];
  NSSavePanel *panel;

  if ([mode isEqual:@"Save"]) {
    panel = [[[[GSTheme theme] savePanelClass] alloc] init];
  }
  else {
    NSOpenPanel *open = [[[[GSTheme theme] openPanelClass] alloc] init];
    BOOL folders = [mode isEqual:@"ChooseFolder"];
    [open setCanChooseFiles:!folders];
    [open
        setCanChooseDirectories:folders || [[_request objectForKey:@"CanChooseFolders"] boolValue]];
    [open setAllowsMultipleSelection:[[_request objectForKey:@"AllowsMultiple"] boolValue]];
    panel = open;
  }
  _panel = panel;
  if ([title length] > 0) {
    [panel setTitle:title];
  }
  if ([prompt length] > 0) {
    [panel setPrompt:prompt];
  }
  [panel setAccessoryView:[self accessoryView]];
  [self applyFilter];
  [panel setDelegate:self];
}

#pragma mark - Accessory view (S-PLAT-717)

static NSTextField *Label(NSString *text)
{
  NSTextField *label = [[NSTextField alloc] initWithFrame:NSZeroRect];
  [label setStringValue:text];
  [label setEditable:NO];
  [label setSelectable:NO];
  [label setBezeled:NO];
  [label setDrawsBackground:NO];
  [label setAlignment:NSRightTextAlignment];
  [label sizeToFit];
  return label;
}

/* The filter pop-up and the program's choices as rows of a form: labels
 * right-aligned in one column, the controls beside them.  nil when the
 * request has neither. */
- (NSView *)accessoryView
{
  NSArray *filters = [_request objectForKey:@"Filters"];
  NSArray *choices = [_request objectForKey:@"Choices"];
  NSMutableArray *rows = [NSMutableArray array];
  CGFloat labelWidth = 0, controlWidth = GWPrefsPopUpWidth, height, y;
  NSView *view;

  if ([filters count] > 0) {
    _filterPopUp = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    for (NSDictionary *filter in filters) {
      NSString *name = [filter objectForKey:@"Name"];
      /* Added under an empty title, which the item before no longer has:
       * equal names would fold into one item. */
      [_filterPopUp addItemWithTitle:@""];
      [[_filterPopUp lastItem] setTitle:[name length] > 0 ? name : @"-"];
    }
    [_filterPopUp selectItemAtIndex:[[_request objectForKey:@"CurrentFilter"] integerValue]];
    [_filterPopUp setTarget:self];
    [_filterPopUp setAction:@selector(filterChanged:)];
    [rows addObject:@[ Label(GWLocalized(@"Show:", @"file panel filter label")), _filterPopUp ]];
  }
  for (NSDictionary *choice in choices) {
    NSArray *options = [choice objectForKey:@"Options"];
    NSString *value = [choice objectForKey:@"Default"];
    if ([options count] > 0) {
      NSPopUpButton *popUp = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
      for (NSDictionary *option in options) {
        [popUp addItemWithTitle:@""];
        [[popUp lastItem] setTitle:[option objectForKey:@"Label"]];
        [[popUp lastItem] setRepresentedObject:[option objectForKey:@"ID"]];
        if ([[option objectForKey:@"ID"] isEqual:value]) {
          [popUp selectItem:[popUp lastItem]];
        }
      }
      [_choiceControls setObject:popUp forKey:[choice objectForKey:@"ID"]];
      [rows addObject:@[
        Label([[choice objectForKey:@"Label"] stringByAppendingString:@":"]), popUp
      ]];
    }
    else {
      NSButton *box = [[NSButton alloc] initWithFrame:NSZeroRect];
      [box setButtonType:NSSwitchButton];
      [box setTitle:[choice objectForKey:@"Label"]];
      [box setState:[value isEqual:@"true"] ? NSOnState : NSOffState];
      [box sizeToFit];
      [_choiceControls setObject:box forKey:[choice objectForKey:@"ID"]];
      [rows addObject:@[ [NSNull null], box ]];
    }
  }
  if ([rows count] == 0) {
    return nil;
  }
  for (NSArray *row in rows) {
    id label = [row objectAtIndex:0];
    NSView *control = [row objectAtIndex:1];
    if (label != [NSNull null]) {
      labelWidth = MAX(labelWidth, NSWidth([label frame]));
    }
    controlWidth = MAX(controlWidth, NSWidth([control frame]));
  }
  height = GWPrefsTopMargin + GWPrefsBottomMargin + [rows count] * GWPanelFieldHeight +
           ([rows count] - 1) * GWPrefsLineGap;
  view = [[NSView alloc]
      initWithFrame:NSMakeRect(0, 0,
                               2 * GWPrefsSideMargin + labelWidth + GWPrefsLabelGap + controlWidth,
                               height)];
  y = height - GWPrefsTopMargin - GWPanelFieldHeight;
  for (NSArray *row in rows) {
    id label = [row objectAtIndex:0];
    NSView *control = [row objectAtIndex:1];
    CGFloat controlX = GWPrefsSideMargin + labelWidth + GWPrefsLabelGap;
    if (label != [NSNull null]) {
      CGFloat labelHeight = NSHeight([label frame]);
      [label
          setFrame:NSMakeRect(GWPrefsSideMargin, y + floor((GWPanelFieldHeight - labelHeight) / 2),
                              labelWidth, labelHeight)];
      [view addSubview:label];
    }
    [control setFrame:NSMakeRect(controlX, y,
                                 [control isKindOfClass:[NSPopUpButton class]]
                                     ? controlWidth
                                     : NSWidth([control frame]),
                                 GWPanelFieldHeight)];
    [view addSubview:control];
    y -= GWPanelFieldHeight + GWPrefsLineGap;
  }
  return view;
}

#pragma mark - Filters (S-PLAT-716)

- (NSDictionary *)currentFilter
{
  NSArray *filters = [_request objectForKey:@"Filters"];
  NSInteger index = _filterPopUp != nil ? [_filterPopUp indexOfSelectedItem] : -1;

  return index >= 0 && (NSUInteger)index < [filters count] ? [filters objectAtIndex:index] : nil;
}

/* An open panel also gets the filter as file types where every pattern is
 * a plain "*.ext", which list views of the panel read.  A save panel does
 * not: its types would change the name the user typed. */
- (void)applyFilter
{
  NSMutableArray *types = [NSMutableArray array];

  if ([[self mode] isEqual:@"Save"]) {
    return;
  }
  for (NSString *pattern in [[self currentFilter] objectForKey:@"Patterns"]) {
    NSString *extension = [pattern hasPrefix:@"*."] ? [pattern substringFromIndex:2] : nil;
    if ([extension length] == 0 ||
        [extension
            rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"*?[]/"]]
                .location != NSNotFound) {
      types = nil;
      break;
    }
    [types addObject:extension];
  }
  [_panel setAllowedFileTypes:[types count] > 0 ? types : nil];
  [_panel setAllowsOtherFileTypes:NO];
}

- (void)filterChanged:(id)sender
{
  [self applyFilter];
  /* The panel loads the folder again when its name filter changes. */
  [_panel setDelegate:nil];
  [_panel setDelegate:self];
}

- (BOOL)showsName:(NSString *)path
{
  BOOL folder = NO;
  NSDictionary *filter = [self currentFilter];

  if (filter == nil ||
      ([[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] && folder)) {
    return YES;
  }
  return GWFilePanelNameMatchesFilter([path lastPathComponent], filter);
}

- (BOOL)panel:(id)sender shouldShowFilename:(NSString *)filename
{
  return [self showsName:filename];
}

- (BOOL)panel:(id)sender shouldEnableURL:(NSURL *)url
{
  return [self showsName:[url path]];
}

/* Asked when OK is pressed and the panel is about to close with these
 * names: the only sign of OK an open panel gives outside a modal loop. */
- (BOOL)panel:(id)sender isValidFilename:(NSString *)filename
{
  _accepted = YES;
  return YES;
}

#pragma mark - Showing and closing

- (void)show
{
  NSString *folder = [_request objectForKey:@"Folder"];
  NSString *file = [_request objectForKey:@"File"];
  NSString *name = [_request objectForKey:@"Name"];

  if (file != nil) {
    folder = [file stringByDeletingLastPathComponent];
    name = [file lastPathComponent];
  }
  if (folder == nil) {
    folder = NSHomeDirectory();
  }
  [_panel _setupForDirectory:folder file:name != nil ? name : @""];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(panelWillClose:)
                                               name:NSWindowWillCloseNotification
                                             object:_panel];
  [self placeOverParent];
  [NSApp activateIgnoringOtherApps:YES];
  /* Without a completion handler the panel's buttons would end whatever
   * modal loop the application runs. */
  [_panel beginWithCompletionHandler:^(NSInteger result){
  }];
  [_panel orderFrontRegardless];
  [self makeTransient];
}

/* S-PLAT-717: the panel opens centered on the program's window. */
- (void)placeOverParent
{
  GWWindowServer *server = [GWWindowServer sharedServer];
  GWWindowID parent = [[_request objectForKey:@"ParentWindow"] unsignedLongValue];
  NSRect content, frame = [_panel frame];
  NSSize root = [server rootSize];

  if (parent == 0 || ![server getRootRect:&content ofWindow:parent]) {
    [_panel center];
    return;
  }
  /* Root coordinates count from the top. */
  frame.origin.x = floor(NSMidX(content) - NSWidth(frame) / 2);
  frame.origin.y = floor(root.height - NSMidY(content) - NSHeight(frame) / 2);
  frame.origin.x = MAX(0, MIN(frame.origin.x, root.width - NSWidth(frame)));
  frame.origin.y = MAX(0, MIN(frame.origin.y, root.height - NSHeight(frame)));
  [_panel setFrameOrigin:frame.origin];
}

/* S-PLAT-717: and belongs to it: transient for it, so the window manager
 * keeps it above that window.  The panel has its X window once shown. */
- (void)makeTransient
{
  GWWindowServer *server = [GWWindowServer sharedServer];
  long parent = [[_request objectForKey:@"ParentWindow"] longValue];
  GWWindowID own = [server windowIDForWindow:_panel];

  if (parent != 0 && own != 0) {
    [server setLongs:&parent count:1 type:@"WINDOW" property:@"WM_TRANSIENT_FOR" window:own];
  }
}

- (void)dismiss
{
  if (!_finished) {
    _accepted = NO;
    [_panel cancel:nil];
  }
}

- (void)panelWillClose:(NSNotification *)note
{
  NSMutableDictionary *reply = [NSMutableDictionary dictionary];
  NSMutableDictionary *choices = [NSMutableDictionary dictionary];
  NSArray *paths;

  if (_finished) {
    return;
  }
  _finished = YES;
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:NSWindowWillCloseNotification
                                                object:_panel];
  if ([_panel isKindOfClass:[NSOpenPanel class]]) {
    paths = [(NSOpenPanel *)_panel filenames];
  }
  else {
    paths = [_panel filename] != nil ? @[ [_panel filename] ] : @[];
  }
  [reply setObject:_accepted ? @"OK" : @"Cancel" forKey:@"Result"];
  [reply setObject:paths forKey:@"Paths"];
  if (_filterPopUp != nil) {
    [reply setObject:@([_filterPopUp indexOfSelectedItem]) forKey:@"CurrentFilter"];
  }
  for (NSString *identifier in _choiceControls) {
    id control = [_choiceControls objectForKey:identifier];
    if ([control isKindOfClass:[NSPopUpButton class]]) {
      id value = [[control selectedItem] representedObject];
      if (value != nil) {
        [choices setObject:value forKey:identifier];
      }
    }
    else {
      [choices setObject:[control state] == NSOnState ? @"true" : @"false" forKey:identifier];
    }
  }
  [reply setObject:choices forKey:@"Choices"];
  [_panel setDelegate:nil];
  _finish(reply);
  _onClose(self);
}

@end

@implementation GWFilePanels {
  GWFilePanelServer *_server;
  GWFileChooserPortal *_portal;
  /* RequestID -> GWFilePanelSession */
  NSMutableDictionary *_sessions;
}

- (BOOL)start
{
  NSString *name = GWFilePanelServerNameIn([[NSProcessInfo processInfo] environment]);

  _sessions = [NSMutableDictionary dictionary];
  _server = [[GWFilePanelServer alloc] initWithPresenter:self];
  if (![_server vendWithName:name]) {
    NSLog(@"WorkspaceNext: %@ is served by another process", name);
    _server = nil;
    return NO;
  }
  /* Programs that ask only through the portal get the same panels
   * (S-PLAT-720); a portal of another process keeps its name. */
  _portal = [[GWFileChooserPortal alloc] initWithPresenter:self];
  if (![_portal registerAtAddress:nil]) {
    _portal = nil;
  }
  return YES;
}

- (void)stop
{
  [_portal unregister];
  _portal = nil;
  [_server stop];
  _server = nil;
}

- (void)presentFilePanel:(NSDictionary *)request finish:(void (^)(NSDictionary *))finish
{
  NSString *identifier = [request objectForKey:@"RequestID"];
  __weak GWFilePanels *weakSelf = self;
  GWFilePanelSession *session =
      [[GWFilePanelSession alloc] initWithRequest:request
                                           finish:finish
                                          onClose:^(GWFilePanelSession *closed) {
                                            [weakSelf sessionClosed:closed];
                                          }];

  [_sessions setObject:session forKey:identifier];
  [session show];
}

- (void)dismissFilePanel:(NSString *)requestID
{
  [[_sessions objectForKey:requestID] dismiss];
}

- (void)sessionClosed:(GWFilePanelSession *)session
{
  NSString *identifier = [session.request objectForKey:@"RequestID"];

  /* The panel goes once its close has finished. */
  [_sessions performSelector:@selector(removeObjectForKey:) withObject:identifier afterDelay:0];
}

@end
