/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSavedSearchCommands.h"
#import "GWAppDelegate.h"
#import "GWLocalization.h"
#import "GWOperationsQuestion.h"
#import "GWSidebarSearches.h"

static NSString *const Extension = @"savedSearch";

static NSString *Quoted(NSString *name)
{
  return [NSString stringWithFormat:@"%C%@%C", (unichar)0x201C, name ?: @"", (unichar)0x201D];
}

NSString *GWSavedSearchesFolder(void)
{
  NSString *library =
      [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES) firstObject]
          ?: [NSHomeDirectory() stringByAppendingPathComponent:@"Library"];
  return [library stringByAppendingPathComponent:@"Saved Searches"];
}

void GWSaveSearchSpec(GWSearchSpec *spec, NSString *suggestedName)
{
  NSString *reason = nil;
  if ([GWSavedSearch rawQueryOfSpec:spec error:&reason] == nil) {
    [GWOperationsQuestion tellTitle:GWLocalized(@"The search cannot be saved.", @"alert title")
                               text:reason];
    return;
  }
  NSString *folder = GWSavedSearchesFolder();
  [[NSFileManager defaultManager] createDirectoryAtPath:folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSSavePanel *panel = [NSSavePanel savePanel];
  [panel setTitle:GWLocalized(@"Save Search", @"window title")];
  [panel setRequiredFileType:Extension];
  /* (T-036) The panel offers listing the search in the sidebar
   * (S-SRCH-500, S-SRCH-505). */
  NSButton *addToSidebar = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 200, 24)];
  [addToSidebar setButtonType:NSSwitchButton];
  [addToSidebar setTitle:GWLocalized(@"Add to sidebar", @"checkbox")];
  [addToSidebar sizeToFit];
  [panel setAccessoryView:addToSidebar];
  NSString *name = [suggestedName length] > 0
                       ? suggestedName
                       : GWLocalized(@"Untitled", @"name of a new saved search");
  if ([panel runModalForDirectory:folder file:name] != NSOKButton) {
    return;
  }
  NSString *path = [panel filename];
  if (![[path pathExtension] isEqualToString:Extension]) {
    path = [path stringByAppendingPathExtension:Extension];
  }
  if (![GWSavedSearch writeSpec:spec toFile:path error:&reason]) {
    [GWOperationsQuestion tellTitle:GWLocalized(@"The search cannot be saved.", @"alert title")
                               text:reason];
    return;
  }
  if ([addToSidebar state] == NSOnState) {
    GWSidebarAddSavedSearch(path);
  }
}

BOOL GWOpenSavedSearchItem(GWItem *item)
{
  if (item.kind != GWItemKindFile ||
      [[item.path pathExtension] caseInsensitiveCompare:Extension] != NSOrderedSame) {
    return NO;
  }
  GWAppDelegate *app = (GWAppDelegate *)[NSApp delegate];
  /* (T-036) A window already showing it comes to the front (S-SRCH-007). */
  for (GWViewerWindowController *open in app.viewers) {
    if ([open.savedSearchPath isEqualToString:item.path]) {
      [open showWindow:nil];
      return YES;
    }
  }
  NSString *reason = nil;
  GWSearchSpec *spec = [GWSavedSearch specWithContentsOfFile:item.path error:&reason];
  if (spec == nil) {
    /* Never run with a term left out: it would find other files than the
     * file says (S-SRCH-503). */
    [GWOperationsQuestion
        tellTitle:[NSString stringWithFormat:GWLocalized(@"The saved search %@ cannot be shown.",
                                                         @"alert title"),
                                             Quoted([GWSavedSearch titleOfFile:item.path])]
             text:reason];
    return YES;
  }
  /* The window opens over the folder searched; a search of the computer
   * over the home folder. */
  NSString *folder = [GWSavedSearch openFolderForSpec:spec];
  if (![spec.scope isEqualToString:GWSearchScopeComputer]) {
    spec.scope = folder;
  }
  GWViewerWindowController *viewer = [app openFolderAtPath:folder newBrowser:NO];
  [viewer showSavedSearch:spec title:[GWSavedSearch titleOfFile:item.path]];
  viewer.savedSearchPath = item.path;
  return YES;
}
