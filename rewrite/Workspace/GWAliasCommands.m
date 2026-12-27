/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAliasCommands.h"
#import "GWCustomIcons.h"
#import "GWImageDrawing.h"
#import "GWLinkArrow.h"
#import "GWLocalization.h"
#import "GWOperationsQuestion.h"

/* Private to the classes; declared here so the categories reach them. */
@interface GWOperations (GWAliasesStart)
- (void)startAll:(NSArray *)requests then:(void (^)(NSArray *operations))then;
@end

@interface GWDesktopWindowController (GWAliasesSelection)
- (NSArray *)selectedFilePaths;
- (NSArray *)selectedItemPaths;
@end

static NSString *Quoted(NSString *name)
{
  return [NSString stringWithFormat:@"%C%@%C", (unichar)0x201C, name ?: @"", (unichar)0x201D];
}

@implementation GWOperations (GWAliases)

- (void)makeAliasesOfPaths:(NSArray *)paths then:(void (^)(NSArray *operations))then
{
  /* A request names items of one folder (S-OPS-002). */
  NSMutableArray *folders = [NSMutableArray array];
  NSMutableDictionary *names = [NSMutableDictionary dictionary];
  for (NSString *path in paths) {
    NSString *standard = [path stringByStandardizingPath];
    NSString *folder = [standard stringByDeletingLastPathComponent];
    NSMutableArray *list = [names objectForKey:folder];
    if (list == nil) {
      list = [NSMutableArray array];
      [names setObject:list forKey:folder];
      [folders addObject:folder];
    }
    [list addObject:[standard lastPathComponent]];
  }
  NSMutableArray *requests = [NSMutableArray array];
  for (NSString *folder in folders) {
    [requests addObject:[GWOperationRequest requestWithKind:GWOperationKindAlias
                                                     source:folder
                                                destination:folder
                                                      names:[names objectForKey:folder]]];
  }
  if ([requests count] > 0) {
    [self startAll:requests then:then];
  }
}

- (void)showOriginalOfPath:(NSString *)path
{
  NSString *original = [GWAlias originalOfItemAtPath:path];
  if (original == nil) {
    [GWOperationsQuestion
        tellTitle:[NSString stringWithFormat:GWLocalized(@"The original of %@ could not be found.",
                                                         @"alert title"),
                                             Quoted([path lastPathComponent])]
             text:nil];
    return;
  }
  [self.host operationsShowItems:@[ [original lastPathComponent] ]
                        inFolder:[original stringByDeletingLastPathComponent]];
}

@end

NSArray *GWItemsOpeningAliases(NSArray *items)
{
  NSMutableArray *opened = [NSMutableArray arrayWithCapacity:[items count]];
  for (GWItem *item in items) {
    if (item.kind != GWItemKindFile || ![GWAlias isAliasFileAtPath:item.path]) {
      [opened addObject:item];
      continue;
    }
    NSString *original = [GWAlias originalOfItemAtPath:item.path];
    GWItem *target = original != nil ? [GWItem itemAtPath:original] : nil;
    if (target == nil) {
      [GWOperationsQuestion
          tellTitle:[NSString stringWithFormat:GWLocalized(
                                                   @"The alias %@ could not be opened, because the "
                                                   @"original item cannot be found.",
                                                   @"alert title"),
                                               Quoted(item.name)]
               text:nil];
      continue;
    }
    [opened addObject:target];
  }
  return opened;
}

#pragma mark - Icon

NSImage *GWAliasIconForItem(GWItem *item, CGFloat size)
{
  static GWBoundedCache *cache;
  if (cache == nil) {
    cache = GWThemedIconCache(1024);
  }
  /* A link shows what it leads to, so it is its own key; an alias file's
   * picture follows its name alone. */
  NSString *token =
      item.kind == GWItemKindSymbolicLink ? item.path : [[item.name pathExtension] lowercaseString];
  NSString *key = [NSString stringWithFormat:@"%d:%@:%d", (int)item.kind, token, (int)size];
  NSImage *image = [cache objectForKey:key];
  if (image != nil) {
    return image;
  }
  NSImage *plain = [[[NSWorkspace sharedWorkspace] iconForFile:item.path] copy];
  if (plain == nil) {
    return nil;
  }
  [plain setSize:NSMakeSize(size, size)];
  /* Kept for each link, so it holds pixels, not an X window (S-PLAT-653). */
  image = GWImageByDrawing(NSMakeSize(size, size), ^{
    GWDrawImageUpright(plain, NSMakeRect(0, 0, size, size), 1.0);
    GWDrawLinkArrow(NSMakeRect(0, 0, size, size));
  });
  [cache setObject:image forKey:key];
  return image;
}

#pragma mark - Commands

/* Selects the new aliases in the window the command came from, as soon as
 * its folder model lists them: the change notice of the file system
 * reaches the model a moment after the operation ends (S-ALIAS-201). */
@interface GWAliasSelection : NSObject
@property (nonatomic, weak) id window; /* answers -selectItemsNamed: */
@property (nonatomic, copy) NSArray *names;
@property (nonatomic) NSUInteger attempts;
@end

@implementation GWAliasSelection

- (void)attempt
{
  id window = self.window;
  if (window == nil || [self.names count] == 0) {
    return;
  }
  if ([window selectItemsNamed:self.names] == nil || ++self.attempts >= 20) {
    return;
  }
  [self performSelector:@selector(attempt) withObject:nil afterDelay:0.1];
}

@end

/* folder is the folder window shows; aliases made elsewhere (from search
 * results) are not selected there. */
static void SelectNewAliases(NSArray *operations, id window, NSString *folder)
{
  GWOperations *engine = [GWOperations sharedOperations];
  for (GWOperation *operation in operations) {
    if (![[operation.request.destination stringByStandardizingPath]
            isEqual:[folder stringByStandardizingPath]]) {
      continue;
    }
    __weak GWOperation *weakOperation = operation;
    __weak id weakWindow = window;
    [engine afterOperation:operation
                   perform:^{
                     NSMutableArray *names = [NSMutableArray array];
                     for (GWOperationItem *item in weakOperation.completedItems) {
                       if (item.toPath != nil) {
                         [names addObject:[item.toPath lastPathComponent]];
                       }
                     }
                     GWAliasSelection *selection = [[GWAliasSelection alloc] init];
                     selection.window = weakWindow;
                     selection.names = names;
                     [selection attempt];
                   }];
  }
}

@implementation GWViewerWindowController (GWAliasCommands)

- (void)makeAlias:(id)sender
{
  NSString *folder = self.path;
  [[GWOperations sharedOperations] makeAliasesOfPaths:[self selectedPaths]
                                                 then:^(NSArray *operations) {
                                                   SelectNewAliases(operations, self, folder);
                                                 }];
}

- (void)showOriginal:(id)sender
{
  NSArray *paths = [self selectedPaths];
  if ([GWAlias canShowOriginalForPaths:paths]) {
    [[GWOperations sharedOperations] showOriginalOfPath:[paths firstObject]];
  }
}

@end

@implementation GWDesktopWindowController (GWAliasCommands)

- (void)makeAlias:(id)sender
{
  [[GWOperations sharedOperations]
      makeAliasesOfPaths:[self selectedItemPaths]
                    then:^(NSArray *operations) {
                      SelectNewAliases(
                          operations, self,
                          [NSHomeDirectory() stringByAppendingPathComponent:@"Desktop"]);
                    }];
}

- (void)showOriginal:(id)sender
{
  NSArray *paths = [self selectedFilePaths];
  if ([GWAlias canShowOriginalForPaths:paths]) {
    [[GWOperations sharedOperations] showOriginalOfPath:[paths firstObject]];
  }
}

@end
