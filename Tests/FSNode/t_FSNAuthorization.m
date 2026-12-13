/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Which changes the user may make as themselves: a file operation that
 * needs more asks for an administrator password before it starts. Run as
 * root, the test becomes nobody, since root may change everything. */

#include "../../FSNode/FSNAuthorization.m"
#import "FSNAuthorization.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *pathIn(NSString *dir, NSString *name)
{
  return [dir stringByAppendingPathComponent:name];
}

static void makeFile(NSString *path)
{
  FILE *f = fopen([path fileSystemRepresentation], "w");

  if (f != NULL) {
    fclose(f);
  }
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  char tmpl[] = "/tmp/fsnauthXXXXXX";
  NSString *root;
  NSString *openDir;
  NSString *closed;
  NSString *tree;
  NSString *inner;

  if (getuid() == 0 && (setgid(65534) != 0 || setuid(65534) != 0)) {
    PASS(NO, "the test can drop root");
    return 0;
  }
  if (mkdtemp(tmpl) == NULL) {
    PASS(NO, "a test folder can be made");
    return 0;
  }
  root = [NSString stringWithUTF8String:tmpl];
  openDir = pathIn(root, @"open");
  closed = pathIn(root, @"closed");
  tree = pathIn(root, @"tree");
  inner = pathIn(tree, @"inner");
  mkdir([openDir fileSystemRepresentation], 0755);
  mkdir([closed fileSystemRepresentation], 0755);
  mkdir([tree fileSystemRepresentation], 0755);
  mkdir([inner fileSystemRepresentation], 0755);
  makeFile(pathIn(openDir, @"a"));
  makeFile(pathIn(closed, @"b"));
  makeFile(pathIn(inner, @"c"));
  chmod([closed fileSystemRepresentation], 0555);
  chmod([inner fileSystemRepresentation], 0555);

  PASS(FSNUserCanChangeDirectory(openDir), "a folder of the user's own takes changes");
  PASS(FSNUserCanChangeDirectory(closed) == NO, "a folder without write permission does not");
  PASS(FSNUserCanChangeDirectory(@"") == NO, "no folder takes no changes");
  PASS(FSNUserCanRemoveItem(pathIn(openDir, @"a")), "an item of a changeable folder can go");
  PASS(FSNUserCanRemoveItem(pathIn(closed, @"b")) == NO,
       "an item of a folder without write permission cannot");

  chmod([openDir fileSystemRepresentation], 01777);
  PASS(FSNUserCanRemoveItem(pathIn(openDir, @"a")),
       "in a sticky folder the user owns, their own item can go");
  chmod([openDir fileSystemRepresentation], 0755);

  PASS(FSNUserCanRemoveTree(tree, 1000) == NO,
       "a folder holding one the user may not empty cannot go with all it holds");
  PASS(FSNUserCanRemoveTree(tree, 1),
       "past the limit of entries to look at, the operation tells instead");
  PASS(FSNUserCanRemoveTree(openDir, 1000), "a folder the user may empty can go");

  PASS(FSNAdministratorCanChangePath(pathIn(root, @"does-not-exist")) == NO,
       "nothing is changed where there is nothing");

  chmod([closed fileSystemRepresentation], 0755);
  chmod([inner fileSystemRepresentation], 0755);
  [[NSFileManager defaultManager] removeFileAtPath:root handler:nil];
  [arp release];
  return 0;
}
