/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "FSNContainerSupport.h"
#import "FSNFunctions.h"
#import "FSNRenameController.h"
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
