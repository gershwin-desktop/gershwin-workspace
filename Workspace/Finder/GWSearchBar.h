/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The bar a folder window shows above its list while it searches: where
 * to search, whether the typed text is a name or contents, the criteria
 * rows of the search modules, progress, Stop and Save.  It only shows and
 * reports; its delegate searches. */

#import "GWSearchQuery.h"
#import <AppKit/AppKit.h>

@class GWSearchBar;

@protocol GWSearchBarDelegate
- (void)searchBarDidChangeScope:(GWSearchBar *)bar;
- (void)searchBarDidChangeMatch:(GWSearchBar *)bar;
- (void)searchBarDidChangeCriteria:(GWSearchBar *)bar;
- (void)searchBarDidChangeHeight:(GWSearchBar *)bar;
- (void)searchBarStop:(GWSearchBar *)bar;
- (void)searchBarSave:(GWSearchBar *)bar;
@end

@interface GWSearchBar : NSView {
  id<GWSearchBarDelegate> delegate; /* not retained */
  NSTextField *searchLabel;
  NSSegmentedControl *scopeControl;
  NSSegmentedControl *matchControl;
  NSProgressIndicator *spinner;
  NSTextField *countLabel;
  NSButton *stopButton;
  NSButton *saveButton;
  NSButton *addButton;
  NSMutableArray *modules;  /* one instance of every module, for this bar */
  NSMutableArray *rowViews; /* FindModuleView */
  NSMutableArray *relays;   /* GWSearchControlRelay */
  NSString *folderName;
}

- (id)initWithFrame:(NSRect)frame delegate:(id<GWSearchBarDelegate>)aDelegate;

/* The height the bar needs for its rows. */
- (CGFloat)preferredHeight;

/* The name the folder scope button shows. */
- (void)setFolderName:(NSString *)name;

- (GWSearchScope)scope;
- (void)setScope:(GWSearchScope)scope;

- (GWSearchMatch)match;
- (void)setMatch:(GWSearchMatch)match;

/* Criteria rows as GWSearchQuery keeps them; a module that has nothing to
 * search for yet (an empty text) is left out. */
- (NSArray *)rows;
- (void)setRows:(NSArray *)rows;

- (void)setSearching:(BOOL)searching;
- (void)setResultCount:(NSUInteger)count;
- (void)setSaveEnabled:(BOOL)flag;

/* Called by FindModuleView. */
- (NSArray *)modules;
/* Whether a row shows the module. */
- (BOOL)isModuleUsed:(id)module;
- (void)addModule:(id)aview;
- (void)removeModule:(id)aview;
- (void)findModuleView:(id)aview changeModuleTo:(NSString *)mname;

@end
