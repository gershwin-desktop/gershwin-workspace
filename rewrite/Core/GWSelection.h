/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The selection of one presentation (Core.md 2.1): a set of items known by
 * identity, ordered as the model orders them, with an anchor for Shift
 * ranges and a cursor for the arrow keys. */

#import <Foundation/Foundation.h>

@class GWItemIdentity, GWSelection;

@protocol GWSelectionObserver <NSObject>
/* Once per gesture, not once per item passed over (S-CORE-052). */
- (void)selectionDidChange:(GWSelection *)selection;
@end

@interface GWSelection : NSObject

@property (nonatomic, weak) id<GWSelectionObserver> observer;

/* The selected identities in model order. */
@property (nonatomic, readonly, copy) NSArray *identities;
@property (nonatomic, readonly, strong) GWItemIdentity *anchor;
@property (nonatomic, readonly, strong) GWItemIdentity *cursor;

/* The model's items in order.  Handing the same order again keeps the
 * selection and the Shift range; a new order keeps the selected items by
 * identity and clears the range; items that are gone leave the selection
 * (S-CORE-046, S-CORE-053). */
- (void)setOrderedIdentities:(NSArray *)identities;

- (BOOL)containsIdentity:(GWItemIdentity *)identity;
/* How many are selected, without walking the model's order. */
@property (nonatomic, readonly) NSUInteger count;

/* Gestures; each reports at most once. */
- (void)selectOnly:(GWItemIdentity *)identity;
- (void)toggle:(GWItemIdentity *)identity;
- (void)extendTo:(GWItemIdentity *)identity;
/* Moves the cursor without changing what is selected. */
- (void)moveCursorTo:(GWItemIdentity *)identity;
- (void)selectAll;
- (void)clear;

/* A selection set from outside the presentation forgets the Shift range
 * (S-CORE-053). */
- (void)setSelectedIdentities:(NSArray *)identities;

/* Several changes reported as one (a band drag). */
- (void)beginGesture;
- (void)endGesture;

@end
