/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import <GWCore/GWAlias.h>
#import <GWCore/GWAppImage.h>
#import <GWCore/GWArchiving.h>
#import <GWCore/GWAskWithin.h>
#import <GWCore/GWBoundedCache.h>
#import <GWCore/GWClassicFile.h>
#import <GWCore/GWCollectionRules.h>
#import <GWCore/GWCustomIcon.h>
#import <GWCore/GWDSStore.h>
#import <GWCore/GWDecorationQueue.h>
#import <GWCore/GWEventsChangeSource.h>
#import <GWCore/GWExecutableRole.h>
#import <GWCore/GWFolderModel.h>
#import <GWCore/GWFolderViewState.h>
#import <GWCore/GWHiddenPolicy.h>
#import <GWCore/GWItem.h>
#import <GWCore/GWItemInfo.h>
#import <GWCore/GWLocationFile.h>
#import <GWCore/GWLookInsideModel.h>
#import <GWCore/GWMetadataQuery.h>
#import <GWCore/GWNavigationHistory.h>
#import <GWCore/GWOperation.h>
#import <GWCore/GWOperationQueue.h>
#import <GWCore/GWPollingChangeSource.h>
#import <GWCore/GWPreferencesDescriptions.h>
#import <GWCore/GWSavedSearch.h>
#import <GWCore/GWSearchCriteria.h>
#import <GWCore/GWSearchIndex.h>
#import <GWCore/GWSearchMatcher.h>
#import <GWCore/GWSelection.h>
#import <GWCore/GWSettings.h>
#import <GWCore/GWSort.h>
#import <GWCore/GWSortedSearch.h>
#import <GWCore/GWStallGuard.h>
#import <GWCore/GWThumbnailStore.h>
#import <GWCore/GWTrash.h>
#import <GWCore/GWUndoStack.h>
/* List view values and rules (T-033). */
#import <GWCore/GWListSupport.h>
/* Removable and network destinations (T-035). */
#import <GWCore/GWDestination.h>
/* Operations as the administrator (T-036). */
#import <GWCore/GWAdministrator.h>
/* Arrange Logically and Rewind (T-037). */
#import <GWCore/GWLogicalArrangement.h>
#import <GWCore/GWRewind.h>
/* The asynchronous file operation calls (S-OPS-901). */
#import <GWCore/FSFileOperation.h>
