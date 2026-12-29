/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What the icon view's test reads of its stand-ins (IconLayoutStubs.m). */

#import <Foundation/Foundation.h>

/* What the stand-in collection reports as selected; nil for nothing. */
extern NSArray *GWStubSelectedItems;
/* The items the stand-in collection calls selected when a view asks about one. */
extern NSArray *GWStubShownSelection;
/* How many times the view asked for an item's own thumbnail. */
extern NSUInteger GWStubThumbnailRequests;
/* The labels set through the operations layer: {name, label number}. */
NSMutableArray *GWStubLabelRequests(void);
/* The previews the column view built: {path, frame, style}. */
NSMutableArray *GWStubPreviewRequests(void);
/* The badge draws asked of the extension manager: {path, icon rect}. */
NSMutableArray *GWStubBadgeDraws(void);
