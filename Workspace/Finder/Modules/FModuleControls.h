/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * What the search modules' controls have in common: an interface file
 * holding the controls, a popup of how to compare and a text field of
 * what to compare with, stored in the criteria under "how" and "what".
 * Each module is a bundle of its own, so this is header-only.
 */

#ifndef FMODULE_CONTROLS_H
#define FMODULE_CONTROLS_H

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

/* Loads the module's interface file and keeps its controls, leaving the
   window the file holds them in, which is never shown. NO when the file
   cannot be loaded. */
static inline BOOL FModuleLoadControls(NSString *nibName, id owner, id *controls, id *window)
{
  if ([NSBundle loadNibNamed: nibName owner: owner] == NO) {
    return NO;
  }
  [*controls retain];
  [*window release];
  return YES;
}

/* Fills the popup with the localized titles, in the order of their
   indexes in the criteria, and chooses the first. */
static inline void FModuleSetPopUpTitles(NSPopUpButton *popUp, NSArray *titles)
{
  NSUInteger i;

  [popUp removeAllItems];
  for (i = 0; i < [titles count]; i++) {
    [popUp addItemWithTitle: NSLocalizedString([titles objectAtIndex: i], @"")];
  }
  [popUp selectItemAtIndex: 0];
}

/* The text and, when there is a popup, its choice; nil while the text
   is empty, which leaves the module out of the search. */
static inline NSDictionary *FModuleTextCriteria(NSPopUpButton *popUp, NSTextField *field)
{
  NSString *str = [field stringValue];
  NSMutableDictionary *criteria;

  if ([str length] == 0) {
    return nil;
  }
  criteria = [NSMutableDictionary dictionaryWithObject: str forKey: @"what"];
  if (popUp != nil) {
    [criteria setObject: [NSNumber numberWithInteger: [popUp indexOfSelectedItem]]
                 forKey: @"how"];
  }
  return criteria;
}

/* Shows criteria made by FModuleTextCriteria in the controls again. */
static inline void FModuleShowTextCriteria(NSDictionary *info, NSPopUpButton *popUp,
                                           NSTextField *field)
{
  NSNumber *how = [info objectForKey: @"how"];
  NSString *what = [info objectForKey: @"what"];

  if (how != nil) {
    [popUp selectItemAtIndex: [how integerValue]];
  }
  if ([what length] != 0) {
    [field setStringValue: what];
  }
}

#endif /* FMODULE_CONTROLS_H */
