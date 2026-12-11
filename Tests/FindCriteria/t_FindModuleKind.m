/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FindModuleKind - the kind module tells images, movies, music and
 * documents apart by their name extension, as the sidebar searches need,
 * and keeps telling folders and plain files apart.  Headless. */

#include "../../Workspace/Finder/Modules/FModuleKind/FModuleKind.m"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

static NSDictionary *regularFile(void)
{
  return [NSDictionary dictionaryWithObjectsAndKeys:NSFileTypeRegular, NSFileType,
                                                    [NSNumber numberWithInt:0644],
                                                    NSFilePosixPermissions, nil];
}

static BOOL matches(GWSearchKind kind, BOOL isNot, NSString *path, NSDictionary *attrs)
{
  NSDictionary *c = [NSDictionary
      dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:kind], @"what",
                                   [NSNumber numberWithInt:isNot ? 1 : 0], @"how", nil];
  id m = [[FModuleKind alloc] initWithSearchCriteria:c searchTool:nil];
  BOOL r = [m checkPath:path withAttributes:attrs];

  [m release];
  return r;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSDictionary *file = regularFile();
  NSDictionary *exec = [NSDictionary dictionaryWithObjectsAndKeys:NSFileTypeRegular, NSFileType,
                                                                  [NSNumber numberWithInt:0755],
                                                                  NSFilePosixPermissions, nil];

  START_SET("kind groups by name extension");
  PASS(matches(GWSearchKindImage, NO, @"/p/holiday.JPG", file), "a photo is an image");
  PASS(!matches(GWSearchKindImage, NO, @"/p/notes.txt", file), "a text is not");
  PASS(matches(GWSearchKindImage, YES, @"/p/notes.txt", file), "is not an image");
  PASS(matches(GWSearchKindMovie, NO, @"/v/clip.mkv", file), "a movie");
  PASS(matches(GWSearchKindMusic, NO, @"/m/song.flac", file), "music");
  PASS(matches(GWSearchKindDocument, NO, @"/d/letter.odt", file), "a document");
  PASS(!matches(GWSearchKindDocument, NO, @"/d/letter.odt",
                [NSDictionary dictionaryWithObject:NSFileTypeDirectory forKey:NSFileType]),
       "a folder named like a document is no document");
  END_SET("kind groups by name extension");

  START_SET("the kinds that were there before stay");
  PASS(matches(GWSearchKindPlain, NO, @"/d/letter.odt", file), "a document is a plain file");
  PASS(matches(GWSearchKindTool, NO, @"/bin/tool", exec), "an executable is a tool");
  PASS(!matches(GWSearchKindPlain, NO, @"/bin/tool", exec), "and no plain file");
  END_SET("the kinds that were there before stay");

  [arp release];
  return 0;
}
