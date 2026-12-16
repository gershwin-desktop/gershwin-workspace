/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Shared by the interop tests (T-041): where the Finder 10.6 fixtures are,
 * and what the volume under the scratch folder keeps. */

#import "GWExtendedAttributes.h"
#import <Foundation/Foundation.h>

#include <string.h>

/* The fixtures stay in the Workspace's test tree; the tests run in their
 * own directory, four levels below the repository root. */
#define FINDER106 @"../../../../Tests/GWMetadata/interop/fixtures/finder106"

/* Whether the volume holding path takes user attributes at all. */
static inline BOOL XattrSupported(NSString *path)
{
  const char *rep = [path fileSystemRepresentation];
  if (GWXattrSet(rep, "user.gw.probe", "1", 1) != 0) {
    return NO;
  }
  GWXattrRemove(rep, "user.gw.probe");
  return YES;
}

/* The number of com.apple attributes on path; -1 when they cannot be
 * listed. */
static inline int AppleXattrCount(NSString *path)
{
  const char *rep = [path fileSystemRepresentation];
  ssize_t size = GWXattrList(rep, NULL, 0);
  if (size < 0) {
    return -1;
  }
  NSMutableData *list = [NSMutableData dataWithLength:(NSUInteger)size + 1];
  size = GWXattrList(rep, [list mutableBytes], (size_t)size);
  if (size < 0) {
    return -1;
  }
  int count = 0;
  const char *b = [list bytes];
  for (ssize_t at = 0; at < size; at += (ssize_t)strlen(b + at) + 1) {
    if (strncmp(b + at, "user.com.apple.", 15) == 0) {
      count++;
    }
  }
  return count;
}
