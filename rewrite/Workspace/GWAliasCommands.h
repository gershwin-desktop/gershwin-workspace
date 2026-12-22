/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The alias commands of the application (Operations.md part 5): Make
 * Alias, Show Original, opening an alias and the alias badge.  The files
 * themselves are GWAlias's business and are made by the operation engine;
 * this is the layer between the windows and those two. */

#import "GWDesktopWindowController.h"
#import "GWOperations.h"
#import "GWViewerWindowController.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

@interface GWOperations (GWAliases)
/* One make alias operation per folder of paths, the aliases beside their
 * originals (S-ALIAS-201). */
- (void)makeAliasesOfPaths:(NSArray *)paths then:(void (^)(NSArray *operations))then;
/* Shows the original of an alias or link selected in a window of its
 * folder, or says it cannot be found (S-ALIAS-205). */
- (void)showOriginalOfPath:(NSString *)path;
@end

/* items with each alias file replaced by an item for its original; an
 * alias without one is left out after the alert of S-ALIAS-204. */
NSArray *GWItemsOpeningAliases(NSArray *items);

/* The icon of an alias or a symbolic link: the icon of its name and kind
 * with the alias arrow (S-ALIAS-206), cached like the plain icons. */
NSImage *GWAliasIconForItem(GWItem *item, CGFloat size);

@interface GWViewerWindowController (GWAliasCommands)
- (void)makeAlias:(id)sender;
- (void)showOriginal:(id)sender;
@end

@interface GWDesktopWindowController (GWAliasCommands)
- (void)makeAlias:(id)sender;
- (void)showOriginal:(id)sender;
@end
