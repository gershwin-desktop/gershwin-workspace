/*
 * MDIndexingRules.h - which folders and suffixes the indexing preferences
 * accept
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#ifndef MDINDEXING_RULES_H
#define MDINDEXING_RULES_H

#import <Foundation/Foundation.h>

/* Each answers why the entry cannot be added to its list, nil when it can.
 * Indexed folders must not overlap one another or an excluded folder; an
 * excluded folder must lie inside an indexed one without overlapping
 * another excluded one or covering an indexed one. */
NSString *MDIndexingRefusalToIndex(NSString *path, NSArray *indexed, NSArray *excluded);
NSString *MDIndexingRefusalToExclude(NSString *path, NSArray *indexed, NSArray *excluded);
NSString *MDIndexingRefusalOfSuffix(NSString *suffix, NSArray *suffixes);

/* What the pane holds that is not applied yet. The lists and the indexing
 * switch are told apart because they are left differently: edited lists
 * keep the pane from being left, while a flipped switch stays, with its
 * Apply button, until the pane is shown again. The switch counts as
 * changed against the applied value, not the one before the last click.
 *
 * Events: a list edited (listsEdited on), a folder being chosen
 * (choosingPath on, then off), the switch clicked (enabled set), Apply
 * (savedEnabled = enabled, listsEdited off), Revert (everything back to
 * the defaults, listsEdited off). */
typedef struct {
  BOOL listsEdited;
  BOOL choosingPath;
  BOOL enabled;
  BOOL savedEnabled;
} MDIndexingEdits;

/* Whether Apply and Revert have anything to do. */
static inline BOOL
MDIndexingEditsUnapplied(MDIndexingEdits edits)
{
  return edits.listsEdited || edits.enabled != edits.savedEnabled;
}

/* Whether the pane may be left for another one. */
static inline BOOL
MDIndexingEditsMayLeave(MDIndexingEdits edits)
{
  return !edits.listsEdited && !edits.choosingPath;
}

#endif
