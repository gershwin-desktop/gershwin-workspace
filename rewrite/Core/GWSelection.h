/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The selection of one presentation (Core.md 2.1): a set of items known by
 * identity, ordered as the model orders them, with an anchor for Shift
 * ranges and a cursor for the arrow keys. */

#import <Foundation/Foundation.h>

@class GWItemIdentity, GWSelection;

/* The order the selected items are shown in, asked only when a gesture
 * needs a place: a click on one item asks for one place, however many
 * items there are (S-CORE-150).  The presentation that owns the order
 * answers from what it has (a sorted array, the model's own lookup). */
@protocol GWSelectionOrder <NSObject>
- (NSUInteger)selectionOrderCount;
- (GWItemIdentity *)selectionOrderIdentityAtIndex:(NSUInteger)index;
/* NSNotFound for an identity that is not shown. */
- (NSUInteger)selectionOrderIndexOfIdentity:(GWItemIdentity *)identity;
@end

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

/* The items in the order they are shown.  The selected items, the anchor,
 * the cursor and the last Shift range are kept by identity, so they stay
 * with their items when the order changes; items that are gone leave the
 * selection, and the range goes with its anchor (S-CORE-046, S-CORE-053). */
- (void)setOrderedIdentities:(NSArray *)identities;

/* The same, with the order asked of its owner instead of handed over: the
 * selection keeps no table of every item.  The owner says when its order
 * changed: -orderDidChange looks up what is selected (and nothing else),
 * -orderDidChangeRemoving: is told what went and looks up nothing. */
@property (nonatomic, weak) id<GWSelectionOrder> order;
- (void)orderDidChange;
- (void)orderDidChangeRemoving:(NSArray *)identities;

/* The places of the selected items in the order, ascending. */
- (NSIndexSet *)indexes;
/* Every item of the order is selected. */
- (BOOL)coversOrder;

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
/* The same for identities the caller took from the order just now: none
 * is looked up. */
- (void)setSelectedShownIdentities:(NSArray *)identities;

/* Several changes reported as one (a band drag). */
- (void)beginGesture;
- (void)endGesture;

@end
