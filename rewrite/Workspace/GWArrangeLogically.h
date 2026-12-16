/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Arrange Logically in a folder window (S-VIEW-050 to S-VIEW-066): the
 * view's side of the arrangement GWCore computes, and the move of icons to
 * new places over the time of a Clean Up. */

#import "GWIconLayout.h"
#import <GWCore/GWCore.h>

/* The arrangement of the icons layout shows, nil when nothing is to
 * happen (S-VIEW-051).  visible is the size the icons are seen in, width
 * that width as if a vertical scroller were shown (S-VIEW-059). */
GWLogicalArrangement *GWLogicalArrangementOfLayout(GWIconLayout *layout, NSString *folder,
                                                   NSSize visible, CGFloat width);

/* Gives the entry point the Green label and each GNUmakefile the Blue one
 * (S-VIEW-065). */
void GWApplyLogicalLabels(GWLogicalArrangement *arrangement, NSArray *items);

/* Moves the icons of layout from the places in from to the places it
 * holds now, easing in and out (S-VIEW-064).  Call it once the new places
 * are stored: the steps in between are shown, never meant to be kept. */
void GWAnimateIconsFromPlaces(GWIconLayout *layout, NSDictionary *from);
