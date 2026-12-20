/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Info window controller's own source, built with ARC like the
 * application, so a test reaches the section list and the open-section
 * memory it keeps in static helpers without making a window. */

#include "GWInspectorWindowController.m"

NSArray *ShimSectionTitles(void)
{
  NSMutableArray *titles = [NSMutableArray array];
  for (NSUInteger i = 0; i < SectionCount; i++) {
    [titles addObject:SectionTitle(i)];
  }
  return titles;
}

/* Whether section index is open, read as a window would, from a
 * controller that was never given a window. */
BOOL ShimSectionIsOpen(NSUInteger index)
{
  GWInspectorWindowController *controller = [GWInspectorWindowController alloc];
  return [controller isOpen:index];
}
