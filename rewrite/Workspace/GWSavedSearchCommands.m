/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSavedSearchCommands.h"
#import "GWAppDelegate.h"
#import "GWOperationsQuestion.h"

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
    [GWOperationsQuestion tellTitle:@"The search cannot be saved." text:reason];
    return;
  }
  NSString *folder = GWSavedSearchesFolder();
  [[NSFileManager defaultManager] createDirectoryAtPath:folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSSavePanel *panel = [NSSavePanel savePanel];
  [panel setTitle:@"Save Search"];
  [panel setRequiredFileType:Extension];
  NSString *name = [suggestedName length] > 0 ? suggestedName : @"Untitled";
  if ([panel runModalForDirectory:folder file:name] != NSOKButton) {
    return;
  }
  NSString *path = [panel filename];
  if (![[path pathExtension] isEqualToString:Extension]) {
    path = [path stringByAppendingPathExtension:Extension];
  }
  if (![GWSavedSearch writeSpec:spec toFile:path error:&reason]) {
    [GWOperationsQuestion tellTitle:@"The search cannot be saved." text:reason];
  }
}

BOOL GWOpenSavedSearchItem(GWItem *item)
{
  if (item.kind != GWItemKindFile ||
      [[item.path pathExtension] caseInsensitiveCompare:Extension] != NSOrderedSame) {
    return NO;
  }
  NSString *reason = nil;
  GWSearchSpec *spec = [GWSavedSearch specWithContentsOfFile:item.path error:&reason];
  if (spec == nil) {
    /* Never run with a term left out: it would find other files than the
     * file says (S-SRCH-503). */
    [GWOperationsQuestion
        tellTitle:[NSString stringWithFormat:@"The saved search %@ cannot be shown.",
                                             Quoted([[item.path lastPathComponent]
                                                 stringByDeletingPathExtension])]
             text:reason];
    return YES;
  }
  /* The window opens over the folder searched; a search of the computer
   * over the home folder. */
  NSString *folder = spec.scope;
  BOOL isFolder = NO;
  if ([folder isEqualToString:GWSearchScopeComputer] ||
      ![[NSFileManager defaultManager] fileExistsAtPath:folder isDirectory:&isFolder] ||
      !isFolder) {
    folder = NSHomeDirectory();
    if (![spec.scope isEqualToString:GWSearchScopeComputer]) {
      spec.scope = folder;
    }
  }
  GWAppDelegate *app = (GWAppDelegate *)[NSApp delegate];
  GWViewerWindowController *viewer = [app openFolderAtPath:folder newBrowser:NO];
  [viewer showSavedSearch:spec title:[[item.path lastPathComponent] stringByDeletingPathExtension]];
  return YES;
}
