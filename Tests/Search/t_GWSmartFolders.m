/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GWSearchQuery.h"
#import "GWSmartFolders.h"
#import <MDKit/GWSavedSearch.h>

/* A smart folder is the search a folder window shows, kept in a file other
 * file managers read too; it comes back as the same search. */
int main(void)
{
  CREATE_AUTORELEASE_POOL(arp);
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *tmp = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_GWSmartFolders_%d",
                                                                [[NSProcessInfo processInfo]
                                                                    processIdentifier]]];
  NSString *file = [tmp stringByAppendingPathComponent:@"Photos.savedSearch"];
  NSString *err = nil;

  [fm createDirectoryAtPath:tmp withIntermediateDirectories:YES attributes:nil error:NULL];

  START_SET("a search saved by a folder window");
  {
    GWSearchQuery *q = [GWSearchQuery builtInQuery:GWSearchBuiltInAllImages];
    GWSearchQuery *back;
    GWSavedSearch *raw;

    [q setFolderPath:tmp];
    [q setText:@"beach"];
    PASS([GWSmartFolders writeQuery:q toPath:file error:&err], "it is written");
    raw = [GWSavedSearch savedSearchWithContentsOfFile:file error:&err];
    PASS([[raw rawQuery] rangeOfString:@"public.image"].location != NSNotFound,
         "other file managers read the kind");
    PASS([[raw rawQuery] rangeOfString:@"beach"].location != NSNotFound, "and the name");
    back = [GWSmartFolders queryOfSmartFolderAtPath:file error:&err];
    PASS_EQUAL([back propertyList], [q propertyList], "it reads back as the same search");
  }
  END_SET("a search saved by a folder window");

  START_SET("a smart folder another file manager wrote");
  {
    NSDictionary *plist = [NSDictionary
        dictionaryWithObjectsAndKeys:@"(true) && (kMDItemFSName == \"*tax*\"cd) && "
                                     @"(kMDItemContentTypeTree == \"public.movie\")",
                                     @"RawQuery",
                                     [NSArray arrayWithObject:@"kMDQueryScopeComputer"],
                                     @"SearchScopes", nil];
    NSString *foreign = [tmp stringByAppendingPathComponent:@"Taxes.savedSearch"];
    GWSearchQuery *q;
    NSDictionary *row;

    [[NSDictionary dictionaryWithObject:plist forKey:@"RawQueryDict"] writeToFile:foreign
                                                                       atomically:YES];
    q = [GWSmartFolders queryOfSmartFolderAtPath:foreign error:&err];
    row = [[q rows] lastObject];
    PASS(q != nil, "it is understood");
    PASS([q scope] == GWSearchScopeComputer, "it searches the whole computer");
    PASS_EQUAL([q text], @"tax", "a name it contains is what the search field shows");
    PASS([q match] == GWSearchMatchName, "matched against names");
    PASS([[q rows] count] == 1 && [[row objectForKey:GWSearchRowModuleKey] isEqual:@"FModuleKind"],
         "the kind is a row of its own");

    [[NSDictionary dictionaryWithObjectsAndKeys:@"kMDItemAuthors == \"x\"", @"RawQuery", nil]
        writeToFile:foreign
         atomically:YES];
    err = nil;
    PASS([GWSmartFolders queryOfSmartFolderAtPath:foreign error:&err] == nil && [err length] > 0,
         "one the search bar cannot show is refused with a reason");
  }
  END_SET("a smart folder another file manager wrote");

  START_SET("the sidebar's smart folders");
  {
    NSArray *none = [NSArray array];
    NSArray *one = GWSmartFoldersSidebarPaths(none, @"/a.savedSearch", YES);

    PASS_EQUAL(one, [NSArray arrayWithObject:@"/a.savedSearch"], "one is added");
    PASS_EQUAL(GWSmartFoldersSidebarPaths(one, @"/a.savedSearch", YES), one, "once");
    PASS_EQUAL(GWSmartFoldersSidebarPaths(one, @"/b.savedSearch", YES),
               ([NSArray arrayWithObjects:@"/a.savedSearch", @"/b.savedSearch", nil]),
               "a new one goes last");
    PASS_EQUAL(GWSmartFoldersSidebarPaths(one, @"/a.savedSearch", NO), none, "one is removed");
  }
  END_SET("the sidebar's smart folders");

  [fm removeItemAtPath:tmp error:NULL];
  RELEASE(arp);
  return 0;
}
