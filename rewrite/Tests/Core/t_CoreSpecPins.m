/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Rules of Core.md that no neighbouring test names: a rename keeps its item
 * selected through undo and redo (S-CORE-083), the preview switch is kept
 * per view type (S-CORE-109) and a notice follows the stored values, once
 * per change (S-CORE-110). */

#import "GWFolderListing.h"
#import "GWPreferencesDescriptions.h"
#import "GWSelection.h"
#import "GWSettings.h"
#import "OpsTestSupport.h"
#import "Testing.h"

/* Defaults that live in memory only, so a test never touches the user's. */
@interface PinDefaults : NSUserDefaults {
  NSMutableDictionary *_store;
}
@end

@implementation PinDefaults
- (NSMutableDictionary *)store
{
  if (_store == nil) {
    _store = [[NSMutableDictionary alloc] init];
  }
  return _store;
}
- (id)objectForKey:(NSString *)key
{
  return [[self store] objectForKey:key];
}
- (void)setObject:(id)value forKey:(NSString *)key
{
  [[self store] setObject:value forKey:key];
}
- (void)removeObjectForKey:(NSString *)key
{
  [[self store] removeObjectForKey:key];
}
- (NSDictionary *)dictionaryForKey:(NSString *)key
{
  id value = [[self store] objectForKey:key];
  return [value isKindOfClass:[NSDictionary class]] ? value : nil;
}
@end

/* What a notice finds in the defaults at the moment it arrives. */
@interface StoredAtNotice : NSObject
@property (nonatomic, readonly) NSMutableArray *seen;
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, copy) NSString *key;
@end

@implementation StoredAtNotice
- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _seen = [[NSMutableArray alloc] init];
  }
  return self;
}
- (void)notice:(NSNotification *)note
{
  [_seen addObject:[self.defaults objectForKey:self.key] ?: @"unset"];
}
@end

static GWItem *Named(NSString *folder, NSString *name)
{
  for (GWItem *item in [GWFolderListing itemsInFolder:folder]) {
    if ([item.name isEqual:name]) {
      return item;
    }
  }
  return nil;
}

/* The identities of the folder's items in the order of their names. */
static NSArray *IdentitiesIn(NSString *folder)
{
  NSArray *items = [[GWFolderListing itemsInFolder:folder]
      sortedArrayUsingDescriptors:@[ [NSSortDescriptor sortDescriptorWithKey:@"name"
                                                                   ascending:YES] ]];
  return [items valueForKey:@"identity"];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-CORE-083 Q-A-0200 Q-A-0201 a renamed item stays selected through undo and redo")
  NSString *root = MakeTempFolder();
  NSString *folder = P(root, @"f");
  MakeFolder(root, @"f");
  for (NSString *name in @[ @"a.txt", @"b.txt", @"c.txt" ]) {
    WriteText(P(folder, name), name);
  }
  GWOperationQueue *queue = MakeQueue(root);
  GWItemIdentity *identity = Named(folder, @"b.txt").identity;
  GWSelection *selection = [[[GWSelection alloc] init] autorelease];
  [selection setOrderedIdentities:IdentitiesIn(folder)];
  [selection selectOnly:identity];
  GWOperation *op = RunRequest(queue,
                               [GWOperationRequest renameRequestFrom:P(folder, @"b.txt")
                                                                  to:P(folder, @"z.txt")],
                               nil, NULL);
  PASS(op != nil && Exists(P(folder, @"z.txt")) && !Exists(P(folder, @"b.txt")),
       "the rename is carried out as a file operation");
  PASS(queue.undoStack.undoRecord != nil &&
           queue.undoStack.undoRecord.kind == GWOperationKindRename,
       "and recorded, so it can be undone");
  PASS([Named(folder, @"z.txt").identity isEqual:identity],
       "the renamed item has the identity it had before");
  [selection setOrderedIdentities:IdentitiesIn(folder)];
  PASS([selection.identities isEqualToArray:@[ identity ]],
       "so the selection, kept by identity, still holds it after the rename");
  NSArray *undone = [queue undoWithDelegate:nil error:NULL];
  SpinUntilDone(undone, 10);
  [selection setOrderedIdentities:IdentitiesIn(folder)];
  PASS(Exists(P(folder, @"b.txt")) && [selection.identities isEqualToArray:@[ identity ]],
       "and after undo");
  NSArray *redone = [queue redoWithDelegate:nil error:NULL];
  SpinUntilDone(redone, 10);
  [selection setOrderedIdentities:IdentitiesIn(folder)];
  PASS(Exists(P(folder, @"z.txt")) && [selection.identities isEqualToArray:@[ identity ]],
       "and after redo");
  RemoveFolder(root);
  END_SET("S-CORE-083 Q-A-0200 Q-A-0201 a renamed item stays selected through undo and redo")

  START_SET("S-CORE-109 Q-C-0074 the preview switch is kept per view type")
  PinDefaults *defaults = [[[PinDefaults alloc] init] autorelease];
  GWSettings *settings = [[[GWSettings alloc] initWithDefaults:defaults] autorelease];
  [settings setShowsPreview:YES forViewType:@"icon"];
  [settings setShowsPreview:NO forViewType:@"list"];
  PASS([settings showsPreviewForViewType:@"icon"] && ![settings showsPreviewForViewType:@"list"] &&
           ![settings showsPreviewForViewType:@"column"],
       "each type shows its own value; one never set is off");
  [settings setShowsPreview:YES forViewType:@"column"];
  PASS([settings showsPreviewForViewType:@"icon"] && ![settings showsPreviewForViewType:@"list"] &&
           [settings showsPreviewForViewType:@"column"],
       "setting one type leaves the others as they were");
  GWSettings *again = [[[GWSettings alloc] initWithDefaults:defaults] autorelease];
  PASS([again showsPreviewForViewType:@"icon"] && [again showsPreviewForViewType:@"column"],
       "the values are in the defaults, so another reader finds them");
  END_SET("S-CORE-109 Q-C-0074 the preview switch is kept per view type")

  START_SET("S-CORE-110 Q-B-0208 a notice follows the stored values, once per change")
  PinDefaults *store = [[[PinDefaults alloc] init] autorelease];
  GWSettings *typed = [[[GWSettings alloc] initWithDefaults:store] autorelease];
  StoredAtNotice *group = [[[StoredAtNotice alloc] init] autorelease];
  group.defaults = store;
  group.key = @"GSFileBrowserHideDotFiles";
  [[NSNotificationCenter defaultCenter] addObserver:group
                                           selector:@selector(notice:)
                                               name:GWSettingsDidChangeNotification
                                             object:typed];
  typed.hideDotFiles = YES;
  PASS([group.seen count] == 1 && [[group.seen lastObject] isEqual:@YES],
       "the typed setting announces after the value is stored, once");
  [[NSNotificationCenter defaultCenter] removeObserver:group];

  GWSettingDescription *width = [GWPreferencesDescriptions descriptionForKey:@"browserColsWidth"];
  StoredAtNotice *panel = [[[StoredAtNotice alloc] init] autorelease];
  panel.defaults = store;
  panel.key = @"browserColsWidth";
  StoredAtNotice *local = [[[StoredAtNotice alloc] init] autorelease];
  local.defaults = store;
  local.key = @"browserColsWidth";
  [[NSNotificationCenter defaultCenter] addObserver:panel
                                           selector:@selector(notice:)
                                               name:GWSettingsDidChangeNotification
                                             object:nil];
  [[NSNotificationCenter defaultCenter] addObserver:local
                                           selector:@selector(notice:)
                                               name:width.notification
                                             object:nil];
  [GWPreferencesDescriptions setValue:@200 of:width in:store];
  PASS([panel.seen count] == 1 && [[panel.seen lastObject] isEqual:@"200"],
       "a panel write announces its group after storing the value, once");
  PASS([local.seen count] == 1 && [[local.seen lastObject] isEqual:@"200"],
       "and the setting's own notice follows the stored value too, once");
  [GWPreferencesDescriptions setValue:@200 of:width in:store];
  PASS([panel.seen count] == 1 && [local.seen count] == 1,
       "writing the value that is already there announces nothing");
  [GWPreferencesDescriptions setValue:@150 of:width in:store];
  PASS([panel.seen count] == 2 && [[panel.seen lastObject] isEqual:@"150"] &&
           [local.seen count] == 2,
       "each real change announces once");
  [[NSNotificationCenter defaultCenter] removeObserver:panel];
  [[NSNotificationCenter defaultCenter] removeObserver:local];
  END_SET("S-CORE-110 Q-B-0208 a notice follows the stored values, once per change")

  START_SET(
      "S-CORE-110 Q-B-0208 a distributed notice from another tool is applied as a user change")
  PinDefaults *other = [[[PinDefaults alloc] init] autorelease];
  GWSettings *observer = [[[GWSettings alloc] initWithDefaults:other] autorelease];
  StoredAtNotice *seen = [[[StoredAtNotice alloc] init] autorelease];
  seen.defaults = other;
  seen.key = @"GSFileBrowserHideDotFiles";
  [[NSNotificationCenter defaultCenter] addObserver:seen
                                           selector:@selector(notice:)
                                               name:GWSettingsDidChangeNotification
                                             object:observer];
  NSNumber *foreign = @(getpid() + 1);
  [observer applyExternalNotice:[NSNotification
                                    notificationWithName:@"GSHideDotFilesDidChangeNotification"
                                                  object:nil
                                                userInfo:@{
                                                  @"hide" : @YES,
                                                  GWSettingsSenderKey : foreign
                                                }]];
  PASS(observer.hideDotFiles && [seen.seen count] == 1,
       "another tool's dot-file notice is stored and announced like a user change");
  [observer applyExternalNotice:[NSNotification
                                    notificationWithName:@"GSHideDotFilesDidChangeNotification"
                                                  object:nil
                                                userInfo:@{
                                                  @"hide" : @NO,
                                                  GWSettingsSenderKey : @(getpid())
                                                }]];
  PASS(observer.hideDotFiles && [seen.seen count] == 1,
       "a notice this process posted itself is not applied a second time");
  [observer
      applyExternalNotice:[NSNotification notificationWithName:@"GWSortTypeDidChangeNotification"
                                                        object:nil
                                                      userInfo:@{
                                                        GWSettingsValueKey : @(GWSortBySize),
                                                        GWSettingsSenderKey : foreign
                                                      }]];
  PASS(observer.defaultSortKey == GWSortBySize,
       "another tool's default order is stored as the user's");
  [observer applyExternalNotice:[NSNotification
                                    notificationWithName:@"GWSortTypeDidChangeNotification"
                                                  object:@"/tmp/folder"
                                                userInfo:@{
                                                  GWSettingsValueKey : @(GWSortByDateModified),
                                                  GWSettingsSenderKey : foreign
                                                }]];
  PASS(observer.defaultSortKey == GWSortBySize, "a folder's own order does not change the default");
  [[NSNotificationCenter defaultCenter] removeObserver:seen];
  NSMutableArray *groups = [NSMutableArray array];
  id token =
      [[NSNotificationCenter defaultCenter] addObserverForName:GWSettingsDidChangeNotification
                                                        object:observer
                                                         queue:nil
                                                    usingBlock:^(NSNotification *note) {
                                                      [groups addObject:[note userInfo]];
                                                    }];
  [observer
      applyExternalNotice:[NSNotification
                              notificationWithName:@"GSReservedMountNamesDidChangeNotification"
                                            object:nil
                                          userInfo:@{ GWSettingsSenderKey : foreign }]];
  PASS([groups count] == 1 &&
           [[[groups lastObject] objectForKey:GWSettingsGroupKey] isEqual:GWSettingsGroupNames] &&
           [[[groups lastObject] objectForKey:GWSettingsKeyKey] isEqual:@"GSReservedMountNames"],
       "another tool's reserved mount names are announced as a user change");
  [observer
      applyExternalNotice:[NSNotification
                              notificationWithName:@"GSReservedMountNamesDidChangeNotification"
                                            object:nil
                                          userInfo:@{
                                            GWSettingsSenderKey : @(getpid())
                                          }]];
  PASS([groups count] == 1, "the reserved mount names this process changed are not applied again");
  [[NSNotificationCenter defaultCenter] removeObserver:token];
  END_SET("S-CORE-110 Q-B-0208 a distributed notice from another tool is applied as a user change")

  [pool drain];
  return 0;
}
