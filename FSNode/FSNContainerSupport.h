/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* What the icon, list and column views do alike as containers of the
 * items of a folder, written once for all of them. */

#ifndef FSN_CONTAINER_SUPPORT_H
#define FSN_CONTAINER_SUPPORT_H

#import "FSNodeRep.h"
#import <AppKit/AppKit.h>

@class FSNode;
@class FSNSelectionModel;

/* A view whose keys move a selection model, as the icon and list views. */
@protocol FSNSelectionKeyView
/* Runs step on the view's selection model and shows what it selected. */
- (void)performSelectionKey:(BOOL (^)(FSNSelectionModel *model))step;
@end

/* What a view showing the contents of folder does after a file operation
 * of its info: it selects what the operation brought in and scrolls to it,
 * and opens the name of a single item the user just made for typing.  The
 * host is the view's FSNodeRepContainer and FSNRenameHost. */
void FSNSelectItemsBroughtIn(id host, NSString *folder, NSDictionary *opinfo);

/* What a view showing shown does once the contents of changed were read
 * again: it reloads when it shows changed itself, and when a folder between
 * changed and shown has gone, it shows the folder that holds the first one
 * missing.  The host is the view's FSNodeRepContainer. */
void FSNReloadShownNodeFrom(id host, FSNode *shown, FSNode *changed);

/* The view settings saved for a folder, which its icon, list and column
 * views share: nil when none were saved. */
NSDictionary *FSNFolderViewSettings(FSNode *folder);

/* A copy of a folder's saved view settings for a view to put its own in,
 * empty when none were saved; nil when the folder is gone. */
NSMutableDictionary *FSNFolderViewSettingsToChange(FSNode *folder);

/* Saves settings as the view settings of folder. */
void FSNSaveFolderViewSettings(NSDictionary *settings, FSNode *folder);

/* The info a view shows under its names, from a folder's view settings.
 * What the settings do not hold stays as it is, and an extended info no
 * module gives turns into the plain names. */
void FSNReadFolderInfoType(NSDictionary *settings, FSNInfoType *type, NSString **extType);

/* Puts the info a view shows under its names into a folder's settings. */
void FSNWriteFolderInfoType(NSMutableDictionary *settings, FSNInfoType type, NSString *extType);

/* The indexes of the items in reps, each answering -node, whose node is
 * at one of paths. */
NSIndexSet *FSNIndexesOfRepsAtPaths(NSArray *reps, NSArray *paths);

/* The keys the icon and list views take alike: paging, Home and End
 * scroll; Return renames; Tab walks the names; Escape deselects; any other
 * character selects by name.  The host is the view's FSNodeRepContainer
 * and FSNRenameHost.  Returns NO for a key left to the view itself, such
 * as an arrow. */
BOOL FSNHandleContainerKey(NSView<FSNSelectionKeyView> *view, id host, NSEvent *event);

#endif
