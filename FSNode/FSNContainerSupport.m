/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "FSNContainerSupport.h"
#import "FSNCutMarker.h"
#import "FSNFunctions.h"
#import "FSNRenameController.h"
#import "FSNRenamePolicy.h"
#import "FSNSelectionModel.h"
#import "FSNode.h"
#import "FSNodeRep.h"

void FSNSelectItemsBroughtIn(id host, NSString *folder, NSDictionary *opinfo)
{
  NSString *destination = [opinfo objectForKey:@"destination"];
  NSString *operation = [opinfo objectForKey:@"operation"];
  NSArray *files = [opinfo objectForKey:@"files"];

  if ([destination isEqual:folder] == NO || FSNOperationSelectsArrivals(operation) == NO) {
    return;
  }
  [host selectRepsOfPaths:[destination stringsByAppendingPaths:files]];
  [host scrollSelectionToVisible];
  if ([files count] == 1 && FSNOperationNamesArrival(operation)) {
    [[FSNRenameController sharedController] beginRenameOfRep:[[host selectedReps] lastObject]
                                                      inHost:host];
  }
}

void FSNReloadShownNodeFrom(id host, FSNode *shown, FSNode *changed)
{
  NSArray *components;
  NSUInteger i;

  if ([shown isEqual:changed]) {
    [host reloadContents];
    return;
  }
  if ([shown isSubnodeOfNode:changed] == NO) {
    return;
  }
  components = [FSNode nodeComponentsFromNode:changed toNode:shown];
  for (i = 0; i < [components count]; i++) {
    FSNode *component = [components objectAtIndex:i];

    if ([component isValid] == NO) {
      [host showContentsOfNode:[FSNode nodeWithPath:[component parentPath]]];
      return;
    }
  }
}

static NSString *viewSettingsKey(FSNode *folder)
{
  return [@"viewer_at_" stringByAppendingString:[folder path]];
}

NSDictionary *FSNFolderViewSettings(FSNode *folder)
{
  return [[NSUserDefaults standardUserDefaults] dictionaryForKey:viewSettingsKey(folder)];
}

NSMutableDictionary *FSNFolderViewSettingsToChange(FSNode *folder)
{
  NSDictionary *saved;

  if ([folder isValid] == NO) {
    return nil;
  }
  saved = FSNFolderViewSettings(folder);
  return saved ? [[saved mutableCopy] autorelease] : [NSMutableDictionary dictionary];
}

void FSNSaveFolderViewSettings(NSDictionary *settings, FSNode *folder)
{
  [[NSUserDefaults standardUserDefaults] setObject:settings forKey:viewSettingsKey(folder)];
}

void FSNReadFolderInfoType(NSDictionary *settings, FSNInfoType *type, NSString **extType)
{
  id entry = [settings objectForKey:@"fsn_info_type"];

  if (entry) {
    *type = [entry intValue];
  }
  if (*type == FSNInfoExtendedType) {
    *extType =
        [[FSNodeRep sharedInstance] validExtendedInfoName:[settings objectForKey:@"ext_info_type"]];
    if (*extType == nil) {
      *type = FSNInfoNameType;
    }
  }
}

void FSNWriteFolderInfoType(NSMutableDictionary *settings, FSNInfoType type, NSString *extType)
{
  [settings setObject:[NSNumber numberWithInt:type] forKey:@"fsn_info_type"];
  if (type == FSNInfoExtendedType) {
    [settings setObject:extType forKey:@"ext_info_type"];
  }
}

NSIndexSet *FSNIndexesOfRepsAtPaths(NSArray *reps, NSArray *paths)
{
  NSMutableIndexSet *found = [NSMutableIndexSet indexSet];
  NSSet *wanted;
  NSUInteger i, count = [reps count];

  if ([paths count] == 0) {
    return found;
  }
  wanted = [NSSet setWithArray:paths];
  for (i = 0; i < count; i++) {
    NSString *path = [[[reps objectAtIndex:i] node] path];

    if (path != nil && [wanted containsObject:path]) {
      [found addIndex:i];
    }
  }
  return found;
}

BOOL FSNHandleContainerKey(NSView<FSNSelectionKeyView> *view, id host, NSEvent *event)
{
  NSString *characters = [event characters];
  NSUInteger flags = [event modifierFlags];
  BOOL extend = (flags & NSShiftKeyMask) != 0;
  BOOL commandOrControl = (flags & (NSCommandKeyMask | NSControlKeyMask)) != 0;
  unichar character = [characters length] ? [characters characterAtIndex:0] : 0;

  switch (character) {
    /* Paging, Home and End only scroll; the selection stays, and a name
       being edited would scroll away from its editor. */
    case NSPageUpFunctionKey:
    case NSPageDownFunctionKey:
      [host stopRepNameEditing];
      FSNScrollViewByPage(view, character == NSPageDownFunctionKey);
      return YES;

    case NSHomeFunctionKey:
    case NSEndFunctionKey:
      [host stopRepNameEditing];
      FSNScrollViewToEdge(view, character == NSHomeFunctionKey);
      return YES;

    case NSCarriageReturnCharacter:
    case NSEnterCharacter: {
      NSArray *selected = [host selectedReps];

      /* Return renames, as in the reference; opening is Command-Down and
         Command-O. */
      if ([FSNRenamePolicy keyStartsRenaming:character
                                   modifiers:FSNSelectionModifiersFromEventFlags(flags)
                              selectionCount:[selected count]]) {
        if ([[FSNRenameController sharedController] beginRenameOfRep:[selected lastObject]
                                                              inHost:host] == NO) {
          NSBeep();
        }
        return YES;
      }
      if (flags & (NSAlternateKeyMask | NSControlKeyMask)) {
        [host openSelectionInNewViewer:YES];
      }
      return YES;
    }

    /* Tab walks the names instead of leaving the view, as in the
       reference, whose sidebar never takes the focus. */
    case NSTabCharacter:
    case NSBackTabCharacter:
      if (commandOrControl) {
        return NO;
      }
      [view performSelectionKey:^BOOL(FSNSelectionModel *model) {
        return [model selectNextInNameOrder:(character == NSTabCharacter && extend == NO)];
      }];
      return YES;

    case 0x01B: /* Escape */
      /* The first one ends a pending Cut, the next deselects. */
      if ([FSNCutMarker hasCutPaths]) {
        [FSNCutMarker clear];
        return YES;
      }
      [view performSelectionKey:^BOOL(FSNSelectionModel *model) {
        [model resetTypeSelect];
        return [model deselectAllItems];
      }];
      return YES;

    default:
      break;
  }

  if (character >= 0x20 && character < 0xF700 && commandOrControl == NO) {
    NSTimeInterval when = [event timestamp];

    [view performSelectionKey:^BOOL(FSNSelectionModel *model) {
      return [model typeSelect:characters atTime:when];
    }];
    return YES;
  }
  return NO;
}
