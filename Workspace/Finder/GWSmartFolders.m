/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <AppKit/AppKit.h>

#import "GWSearchQuery.h"
#import "GWSmartFolders.h"

#ifdef HAVE_MDKIT
#import "GWFindCriteria.h"
#import <MDKit/GWSavedSearch.h>
#endif

NSString *const GWSmartFoldersSidebarDidChangeNotification =
    @"GWSmartFoldersSidebarDidChangeNotification";

/* The paths of the smart folders listed in the sidebar, in their order. */
static NSString *const kSidebarDefaultsKey = @"SidebarSmartFolders";

NSArray *GWSmartFoldersSidebarPaths(NSArray *paths, NSString *path, BOOL shown)
{
  NSMutableArray *result = [NSMutableArray arrayWithArray:(paths ? paths : [NSArray array])];

  [result removeObject:path];
  if (shown) {
    [result addObject:path];
  }
  return result;
}

@implementation GWSmartFolders

+ (NSString *)savedSearchesDirectory
{
  return [[[NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES)
      firstObject] stringByAppendingPathComponent:@"Saved Searches"] stringByStandardizingPath];
}

+ (NSArray *)sidebarPaths
{
  NSArray *stored = [[NSUserDefaults standardUserDefaults] arrayForKey:kSidebarDefaultsKey];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSMutableArray *paths = [NSMutableArray array];
  id path;

  for (path in stored) {
    if ([path isKindOfClass:[NSString class]] && [fm fileExistsAtPath:path]) {
      [paths addObject:path];
    }
  }
  return paths;
}

+ (void)setPath:(NSString *)path shownInSidebar:(BOOL)shown
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSArray *paths =
      GWSmartFoldersSidebarPaths([defaults arrayForKey:kSidebarDefaultsKey], path, shown);

  [defaults setObject:paths forKey:kSidebarDefaultsKey];
  [defaults synchronize];
  [[NSNotificationCenter defaultCenter]
      postNotificationName:GWSmartFoldersSidebarDidChangeNotification
                    object:nil];
}

#ifdef HAVE_MDKIT

/* Where a smart folder written elsewhere looks: a folder, or nil for the
 * whole computer. */
static NSString *folderOfScopes(NSArray *scopes)
{
  id scope;

  for (scope in scopes) {
    if ([scope isKindOfClass:[NSString class]] == NO) {
      continue;
    }
    if ([scope hasPrefix:@"/"] || [scope hasPrefix:@"~"]) {
      return [scope stringByExpandingTildeInPath];
    }
    if ([scope isEqual:@"kMDQueryScopeHome"]) {
      return NSHomeDirectory();
    }
  }
  return nil;
}

/* A name or contents row the search field can show takes the field's
 * place, as typed there it would have been written the same way. */
static void moveRowToSearchField(GWSearchQuery *query, NSMutableArray *rows)
{
  NSDictionary *row;

  for (row in rows) {
    NSString *module = [row objectForKey:GWSearchRowModuleKey];
    NSDictionary *c = [row objectForKey:GWSearchRowCriteriaKey];

    if ([module isEqual:@"FModuleName"] && [[c objectForKey:@"how"] intValue] == 0 &&
        [[c objectForKey:@"caseInsensitive"] boolValue]) {
      [query setText:[c objectForKey:@"what"]];
      [query setMatch:GWSearchMatchName];
      [rows removeObjectIdenticalTo:row];
      return;
    }
  }
  for (row in rows) {
    if ([[row objectForKey:GWSearchRowModuleKey] isEqual:@"FModuleContents"]) {
      [query setText:[[row objectForKey:GWSearchRowCriteriaKey] objectForKey:@"what"]];
      [query setMatch:GWSearchMatchContents];
      [rows removeObjectIdenticalTo:row];
      return;
    }
  }
}

+ (GWSearchQuery *)queryOfSmartFolderAtPath:(NSString *)path error:(NSString **)error
{
  NSString *why = nil;
  GWSavedSearch *saved = [GWSavedSearch savedSearchWithContentsOfFile:path error:&why];
  NSMutableArray *rows;
  GWSearchQuery *query;
  NSString *folder;

  if (saved == nil) {
    if (error) {
      *error = why;
    }
    return nil;
  }
  if ([saved workspaceQuery] != nil) {
    query = [GWSearchQuery queryWithPropertyList:[saved workspaceQuery]];
    if (query != nil) {
      return query;
    }
  }
  rows = [[[GWFindCriteria rowsForSavedSearch:saved error:&why] mutableCopy] autorelease];
  if (rows == nil) {
    if (error) {
      *error = [NSString
          stringWithFormat:NSLocalizedString(@"It searches by %@, which a search bar cannot show.",
                                             @""),
                           why];
    }
    return nil;
  }
  folder = folderOfScopes([saved scopes]);
  query = [GWSearchQuery queryInFolder:(folder ? folder : NSHomeDirectory())];
  if (folder == nil) {
    [query setScope:GWSearchScopeComputer];
  }
  moveRowToSearchField(query, rows);
  [query setRows:rows];
  return query;
}

+ (BOOL)writeQuery:(GWSearchQuery *)query toPath:(NSString *)path error:(NSString **)error
{
  NSString *why = nil;
  GWSavedSearch *saved =
      [GWFindCriteria savedSearchForCriteria:[query engineCriteriaAtDate:[NSDate date]]
                                 searchPaths:[query searchPaths]
                                   recursive:YES
                                       error:&why];

  if (saved == nil) {
    if (error) {
      *error = why;
    }
    return NO;
  }
  /* What the search bar shows comes back exactly from this key; the raw
   * query is for other file managers. */
  [saved setWorkspaceQuery:[query propertyList]];
  if ([saved writeToFile:path atomically:YES] == NO) {
    if (error) {
      *error = NSLocalizedString(@"The file could not be written.", @"");
    }
    return NO;
  }
  return YES;
}

+ (void)reportSmartFolderAtPath:(NSString *)path cannotBeShown:(NSString *)reason
{
  NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];

  NSRunAlertPanel(
      [NSString stringWithFormat:NSLocalizedString(@"The smart folder “%@” cannot be opened.", @""),
                                 name],
      @"%@", NSLocalizedString(@"OK", @""), nil, nil, reason ? reason : @"");
}

+ (NSString *)saveQueryWithPanel:(GWSearchQuery *)query suggestedName:(NSString *)name
{
  NSSavePanel *panel = [NSSavePanel savePanel];
  NSButton *sidebar = [[[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 200, 22)] autorelease];
  NSString *dir = [self savedSearchesDirectory];
  NSString *path;
  NSString *why = nil;

  [[NSFileManager defaultManager] createDirectoryAtPath:dir
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [sidebar setButtonType:NSSwitchButton];
  [sidebar setTitle:NSLocalizedString(@"Add to Sidebar", @"")];
  [sidebar setState:NSOnState];
  [sidebar sizeToFit];
  [panel setAccessoryView:sidebar];
  [panel setRequiredFileType:@"savedSearch"];
  [panel setTitle:NSLocalizedString(@"Save", @"")];

  if ([panel
          runModalForDirectory:dir
                          file:[([name length] ? name : NSLocalizedString(@"Untitled", @""))
                                   stringByAppendingPathExtension:@"savedSearch"]] != NSOKButton) {
    return nil;
  }
  path = [panel filename];
  if ([self writeQuery:query toPath:path error:&why] == NO) {
    NSRunAlertPanel(NSLocalizedString(@"The search could not be saved.", @""), @"%@",
                    NSLocalizedString(@"OK", @""), nil, nil, why);
    return nil;
  }
  [self setPath:path shownInSidebar:([sidebar state] == NSOnState)];
  return path;
}

#endif /* HAVE_MDKIT */

@end
