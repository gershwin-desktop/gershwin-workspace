/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAliasCommands.h"
#import "GWOperationsQuestion.h"

/* Private to the classes; declared here so the categories reach them. */
@interface GWOperations (GWAliasesStart)
- (NSArray *)startAll:(NSArray *)requests error:(NSString **)error;
@end

@interface GWDesktopWindowController (GWAliasesSelection)
- (NSArray *)selectedFilePaths;
@end

static NSString *Quoted(NSString *name)
{
  return [NSString stringWithFormat:@"%C%@%C", (unichar)0x201C, name ?: @"", (unichar)0x201D];
}

@implementation GWOperations (GWAliases)

- (NSArray *)makeAliasesOfPaths:(NSArray *)paths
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
  if ([requests count] == 0) {
    return @[];
  }
  return [self startAll:requests error:NULL] ?: @[];
}

- (void)showOriginalOfPath:(NSString *)path
{
  NSString *original = [GWAlias originalOfItemAtPath:path];
  if (original == nil) {
    [GWOperationsQuestion
        tellTitle:[NSString stringWithFormat:@"The original of %@ could not be found.",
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
          tellTitle:[NSString stringWithFormat:@"The alias %@ could not be opened, because the "
                                               @"original item cannot be found.",
                                               Quoted(item.name)]
               text:nil];
      continue;
    }
    [opened addObject:target];
  }
  return opened;
}

#pragma mark - Badge

/* A white tile with a curved arrow, drawn into the lower left corner of
 * an icon, so it reads at any size without artwork. */
static void DrawBadge(CGFloat side)
{
  CGFloat s = MAX(8, floor(side * 0.4));
  NSRect tile = NSMakeRect(1, 1, s, s);
  CGFloat line = MAX(1, s / 12);
  NSBezierPath *frame = [NSBezierPath bezierPathWithRect:NSInsetRect(tile, line / 2, line / 2)];
  [[NSColor whiteColor] set];
  [frame fill];
  [[NSColor blackColor] set];
  [frame setLineWidth:line];
  [frame stroke];
  CGFloat x = NSMinX(tile);
  CGFloat y = NSMinY(tile);
  NSBezierPath *shaft = [NSBezierPath bezierPath];
  [shaft moveToPoint:NSMakePoint(x + s * 0.28, y + s * 0.18)];
  [shaft curveToPoint:NSMakePoint(x + s * 0.6, y + s * 0.6)
        controlPoint1:NSMakePoint(x + s * 0.28, y + s * 0.48)
        controlPoint2:NSMakePoint(x + s * 0.4, y + s * 0.6)];
  [shaft setLineWidth:MAX(1, s * 0.13)];
  [shaft stroke];
  NSBezierPath *head = [NSBezierPath bezierPath];
  [head moveToPoint:NSMakePoint(x + s * 0.56, y + s * 0.82)];
  [head lineToPoint:NSMakePoint(x + s * 0.84, y + s * 0.6)];
  [head lineToPoint:NSMakePoint(x + s * 0.56, y + s * 0.38)];
  [head closePath];
  [head fill];
}

NSImage *GWAliasIconForItem(GWItem *item, CGFloat size)
{
  static NSMutableDictionary *cache;
  if (cache == nil) {
    cache = [NSMutableDictionary dictionary];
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
  image = [[NSImage alloc] initWithSize:NSMakeSize(size, size)];
  [image lockFocus];
  [plain drawInRect:NSMakeRect(0, 0, size, size)
           fromRect:NSZeroRect
          operation:NSCompositeSourceOver
           fraction:1.0];
  DrawBadge(size);
  [image unlockFocus];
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
  NSArray *operations = [[GWOperations sharedOperations] makeAliasesOfPaths:[self selectedPaths]];
  SelectNewAliases(operations, self, self.path);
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
  /* Disks are never changed by a file command (S-DESK-039). */
  NSArray *operations =
      [[GWOperations sharedOperations] makeAliasesOfPaths:[self selectedFilePaths]];
  SelectNewAliases(operations, self,
                   [NSHomeDirectory() stringByAppendingPathComponent:@"Desktop"]);
}

- (void)showOriginal:(id)sender
{
  NSArray *paths = [self selectedFilePaths];
  if ([GWAlias canShowOriginalForPaths:paths]) {
    [[GWOperations sharedOperations] showOriginalOfPath:[paths firstObject]];
  }
}

@end
