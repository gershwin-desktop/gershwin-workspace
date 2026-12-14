/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */
#import <Foundation/Foundation.h>
#import "Testing.h"

/* The label names have one home, the application table, which the Label
 * menu, the Find window and the Inspector all read; the search results window
 * title is in every language.  These read the tables of the source tree. */
int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [[fm currentDirectoryPath]
                     stringByAppendingPathComponent: @"../../Workspace/Resources"];
  NSString *insp = [[fm currentDirectoryPath]
                     stringByAppendingPathComponent: @"../../Inspector/Resources"];
  NSArray *names = @[ @"None", @"Red", @"Orange", @"Yellow", @"Green", @"Blue",
                      @"Purple", @"Grey" ];
  /* What a folder window's search shows; the quotes around a name are the
   * language's own, which may look like the English ones. */
  NSArray *search = @[
    @"Search:", @"This Computer", @"Contents", @"File Name", @"Stop", @"Save",
    @"Add a search criterion", @"1 item", @"%lu items", @"Searching \u201c%@\u201d", @"image",
    @"movie", @"music", @"document",
    /* Smart folders and the searches in the sidebar. */
    @"Today", @"Yesterday", @"Past Week", @"All Images", @"All Movies", @"All Documents",
    @"Search For", @"Add to Sidebar", @"Remove from Sidebar", @"Untitled", @"OK", @"Cancel",
    @"The search could not be saved.", @"The smart folder \u201c%@\u201d cannot be opened.",
    @"It searches by %@, which a search bar cannot show.", @"The file could not be written.",
    @"more than an \"and\" of criteria", @"contents that are empty or contain *, \" or \\",
    @"kinds other than folder, application, image, movie, music and document",
    /* The metadata row and what a smart folder cannot say of it. */
    @"metadata", @"%@ that is not a number", @"%@ that is empty or contains *, \" or \\"
  ];
  NSArray *translated = @[
    @"This Computer", @"File Name", @"Add a search criterion", @"Yesterday", @"All Images",
    @"Add to Sidebar", @"Remove from Sidebar", @"The search could not be saved."
  ];
  NSArray *dirs = [fm directoryContentsAtPath: root];
  NSString *dir;
  NSUInteger langs = 0;

  for (dir in dirs) {
    NSString *lang;
    NSDictionary *tbl;
    NSString *name;

    if (![dir hasSuffix: @".lproj"]) continue;
    lang = [dir stringByDeletingPathExtension];
    tbl = [NSDictionary dictionaryWithContentsOfFile: [NSString
      stringWithFormat: @"%@/%@/Localizable.strings", root, dir]];
    langs++;
    PASS(tbl != nil, "%s table readable", [lang UTF8String]);
    for (name in names) {
      PASS([tbl objectForKey: name] != nil, "%s has the label name %s",
           [lang UTF8String], [name UTF8String]);
    }
    for (name in search) {
      NSString *value = [tbl objectForKey:name];

      PASS(value != nil, "%s has the search string %s", [lang UTF8String], [name UTF8String]);
      /* Short words such as "Stop" can be the same in another language;
       * these cannot. */
      if (![lang isEqual:@"English"] && [translated containsObject:name]) {
        PASS(value != nil && ![value isEqual:name], "%s translates %s", [lang UTF8String],
             [name UTF8String]);
      }
    }
    {
      NSString *change = [tbl objectForKey:@"Change Desktop Background..."];

      PASS(change != nil && ([lang isEqual:@"English"] ||
                             ![change isEqual:@"Change Desktop Background..."]),
           "%s names the Desktop's picture command in its own words", [lang UTF8String]);
    }
    PASS([tbl objectForKey:@"\u201c%@\u201d"] != nil, "%s quotes a folder name", [lang UTF8String]);
    /* The status bar under a folder's contents: the selection and the room
     * left, each with its two values in the order the window gives them. */
    {
      NSString *selected = [tbl objectForKey:@"%lu of %lu selected"];
      NSString *available = [tbl objectForKey:@"%@, %@ available"];

      PASS(selected != nil && [[selected componentsSeparatedByString:@"%lu"] count] == 3,
           "%s tells how many of the items are selected", [lang UTF8String]);
      PASS(available != nil && [[available componentsSeparatedByString:@"%@"] count] == 3,
           "%s tells the room left", [lang UTF8String]);
      PASS([lang isEqual:@"English"] || (![selected isEqual:@"%lu of %lu selected"]
                                         && ![available isEqual:@"%@, %@ available"]),
           "%s says them in its own words", [lang UTF8String]);
    }
    if ([lang isEqual:@"English"]) {
      PASS_EQUAL([tbl objectForKey: @"Grey"], @"Gray", "the label is spelled the US way");
    }
  }
  PASS(langs == 14, "14 languages, found %lu", (unsigned long)langs);

  for (dir in [fm directoryContentsAtPath: insp]) {
    NSDictionary *tbl = [NSDictionary dictionaryWithContentsOfFile: [NSString
      stringWithFormat: @"%@/%@/FinderInfo.strings", insp, dir]];
    NSString *name;

    for (name in names) {
      PASS([tbl objectForKey: name] == nil,
           "Inspector %s has no second copy of the label name %s",
           [dir UTF8String], [name UTF8String]);
    }
  }
  /* Smart folders get the search folder icon, which must exist. */
  {
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile: [[fm
      currentDirectoryPath] stringByAppendingPathComponent:
      @"../../Workspace/WorkspaceInfo.plist"]];
    NSDictionary *t;
    NSString *icon = nil;

    for (t in [info objectForKey: @"NSTypes"]) {
      if ([[t objectForKey: @"NSUnixExtensions"] containsObject: @"savedSearch"])
        icon = [t objectForKey: @"NSIcon"];
    }
    PASS(icon != nil, "a .savedSearch file has an icon of its own");
    PASS(icon != nil && [fm fileExistsAtPath: [[[fm currentDirectoryPath]
      stringByAppendingPathComponent: @"../../Workspace/Resources/Icons"]
      stringByAppendingPathComponent: icon]], "the icon file exists");
  }
  [arp release];
  return 0;
}
