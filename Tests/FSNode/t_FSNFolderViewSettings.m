/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNFolderViewSettings - the icon, list and column views keep a
 * folder's view settings in one place and read its info type alike. */

#import "FSNContainerSupport.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir =
      [NSTemporaryDirectory() stringByAppendingPathComponent:@"t_FSNFolderViewSettings"];
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSString *key = [@"viewer_at_" stringByAppendingString:dir];
  NSMutableDictionary *settings;
  FSNode *folder;
  FSNInfoType type;
  NSString *ext;

  [[NSFileManager defaultManager] createDirectoryAtPath:dir
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [defaults removeObjectForKey:key];
  folder = [FSNode nodeWithPath:dir];

  PASS(FSNFolderViewSettings(folder) == nil, "a folder shown for the first time has no settings");
  settings = FSNFolderViewSettingsToChange(folder);
  PASS(settings != nil && [settings count] == 0, "it gets empty ones to fill in");

  [settings setObject:@"x" forKey:@"other"];
  FSNWriteFolderInfoType(settings, FSNInfoKindType, nil);
  FSNSaveFolderViewSettings(settings, folder);
  PASS_EQUAL([[defaults dictionaryForKey:key] objectForKey:@"other"], @"x",
             "saved settings land under the folder's key");
  PASS_EQUAL([FSNFolderViewSettingsToChange(folder) objectForKey:@"other"], @"x",
             "and come back to be changed, what other views wrote included");

  type = FSNInfoNameType;
  ext = @"keep";
  FSNReadFolderInfoType(FSNFolderViewSettings(folder), &type, &ext);
  PASS(type == FSNInfoKindType, "the info type comes back");
  PASS_EQUAL(ext, @"keep", "a plain info type leaves the extended one alone");

  type = FSNInfoDateType;
  FSNReadFolderInfoType([NSDictionary dictionary], &type, &ext);
  PASS(type == FSNInfoDateType, "a folder that saved no info type keeps the view's");

  type = FSNInfoNameType;
  FSNReadFolderInfoType(
      [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:FSNInfoExtendedType],
                                                 @"fsn_info_type", @"No Such Module",
                                                 @"ext_info_type", nil],
      &type, &ext);
  PASS(type == FSNInfoNameType, "an extended info no module gives falls back to names");

  [defaults removeObjectForKey:key];
  [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
  folder = [FSNode nodeWithPath:dir];
  PASS(FSNFolderViewSettingsToChange(folder) == nil, "a folder that is gone gets none");

  [arp release];
  return 0;
}
