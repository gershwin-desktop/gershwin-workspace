/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Saving a search and opening a saved search (Search.md 1.6).  The file
 * format is GWSavedSearch's; this is the panel, the default place and the
 * window a saved search opens in. */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

/* The user's "Saved Searches" folder in Library (S-SRCH-500). */
NSString *GWSavedSearchesFolder(void);

/* Asks for a name and a place and writes the search there; a search that
 * cannot be saved says why (S-SRCH-503). */
void GWSaveSearchSpec(GWSearchSpec *spec, NSString *suggestedName);

/* Opens a saved search over the folder it searches (S-SRCH-007), or says
 * why it cannot be shown.  NO when item is no saved search, so the
 * caller opens it as anything else. */
BOOL GWOpenSavedSearchItem(GWItem *item);
