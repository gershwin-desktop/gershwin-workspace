/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "FModuleAttribute.h"
#import "FModuleControls.h"
#import "FinderModulesProtocol.h"
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#import <MDKit/MDKQuery.h>

/*
 * Finds files by any other attribute the metadata index holds, such as a
 * photo's camera model or a document's authors: a pop-up of attributes, a
 * pop-up of comparisons for the attribute's type and the value.  Only the
 * index knows these attributes, so the search engine asks the index for
 * every search with this row, and the check on a single file finds
 * nothing.
 */
@interface FModuleAttribute : NSObject <FinderModulesProtocol> {
  NSView *controlsBox;
  NSPopUpButton *attributePopUp;
  NSPopUpButton *howPopUp;
  NSTextField *textField;
}

- (void)attributeChanged:(id)sender;
- (void)howChanged:(id)sender;

@end

@implementation FModuleAttribute

- (void)dealloc
{
  RELEASE(controlsBox);
  RELEASE(attributePopUp);
  RELEASE(howPopUp);
  RELEASE(textField);
  [super dealloc];
}

/* The offered attributes as pop-up items: titled with MDKit's name for
 * them, sorted by it, each carrying the attribute's MDKit name. */
static void fillAttributes(NSPopUpButton *popUp)
{
  NSDictionary *all = [MDKQuery attributesInfo];
  NSBundle *mdkit = [NSBundle bundleForClass:[MDKQuery class]];
  NSMutableArray *items = [NSMutableArray array];
  NSString *name;
  NSArray *item;

  for (name in all) {
    NSDictionary *info = [all objectForKey:name];
    NSString *title = [info objectForKey:@"menu_name"];

    if (FModuleAttributeIsOffered(name, info) && [title length] > 0) {
      title = [mdkit localizedStringForKey:title value:title table:nil];
      [items addObject:[NSArray arrayWithObjects:title, name, nil]];
    }
  }
  [items sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
    return [[a objectAtIndex:0] localizedCaseInsensitiveCompare:[b objectAtIndex:0]];
  }];
  [popUp removeAllItems];
  for (item in items) {
    [popUp addItemWithTitle:[item objectAtIndex:0]];
    [[popUp lastItem] setRepresentedObject:[item objectAtIndex:1]];
  }
}

- (NSString *)selectedAttribute
{
  return [[attributePopUp selectedItem] representedObject];
}

/* Numbers are compared by size, text by where the value is in it. */
- (void)showComparisons
{
  int type =
      [[[MDKQuery attributeWithName:[self selectedAttribute]] objectForKey:@"type"] intValue];

  if (type == FModuleAttributeNumber) {
    FModuleSetPopUpTitles(howPopUp,
                          [NSArray arrayWithObjects:@"is", @"less than", @"greater than", nil]);
  }
  else {
    FModuleSetPopUpTitles(
        howPopUp, [NSArray arrayWithObjects:@"contains", @"is", @"starts with", @"ends with", nil]);
  }
}

- (id)initInterface
{
  self = [super init];

  if (self) {
    /* The same width as the other modules' controls; the row is as wide
     * as the search bar, and the value takes what it adds. */
    controlsBox = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 260, 34)];
    attributePopUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(10, 0, 120, 20) pullsDown:NO];
    howPopUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(135, 0, 115, 20) pullsDown:NO];
    textField = [[NSTextField alloc] initWithFrame:NSMakeRect(255, 0, 0, 20)];
    /* Same frames as the other modules' controls (20 high, flush with the
     * bottom of the row), so every row of the search bar lines up. */
    [attributePopUp setAutoresizingMask:NSViewMaxYMargin];
    [howPopUp setAutoresizingMask:NSViewMaxYMargin];
    [textField setAutoresizingMask:NSViewMaxYMargin | NSViewWidthSizable];
    /* With an action each pop-up tells the search bar that the search
     * changed. */
    [attributePopUp setTarget:self];
    [attributePopUp setAction:@selector(attributeChanged:)];
    [howPopUp setTarget:self];
    [howPopUp setAction:@selector(howChanged:)];

    fillAttributes(attributePopUp);
    [self showComparisons];

    [controlsBox addSubview:attributePopUp];
    [controlsBox addSubview:howPopUp];
    [controlsBox addSubview:textField];
  }

  return self;
}

- (id)initWithSearchCriteria:(NSDictionary *)criteria searchTool:(id)tool
{
  return [super init];
}

- (void)attributeChanged:(id)sender
{
  [self showComparisons];
}

- (void)howChanged:(id)sender
{
}

- (void)setControlsState:(NSDictionary *)info
{
  NSInteger index =
      [attributePopUp indexOfItemWithRepresentedObject:[info objectForKey:FModuleAttributeKey]];

  if (index != -1) {
    [attributePopUp selectItemAtIndex:index];
    [self showComparisons];
  }
  FModuleShowTextCriteria(info, howPopUp, textField);
}

- (id)controls
{
  return controlsBox;
}

- (NSString *)moduleName
{
  return NSLocalizedString(@"metadata", @"");
}

- (NSDictionary *)searchCriteria
{
  NSMutableDictionary *criteria;
  NSDictionary *text = FModuleTextCriteria(howPopUp, textField);

  if (text == nil || [self selectedAttribute] == nil) {
    return nil;
  }
  criteria = [NSMutableDictionary dictionaryWithDictionary:text];
  [criteria setObject:[self selectedAttribute] forKey:FModuleAttributeKey];
  return criteria;
}

- (BOOL)checkPath:(NSString *)path withAttributes:(NSDictionary *)attributes
{
  return NO;
}

- (BOOL)metadataModule
{
  return YES;
}

@end
