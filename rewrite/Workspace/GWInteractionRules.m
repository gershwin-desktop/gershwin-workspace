/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWInteractionRules.h"
#import "GWLocalization.h"
#import <GWCore/GWAdministrator.h>
#import <GWCore/GWItemInfo.h>
#import <GWCore/GWSettings.h>
#import <GWPlatform/GWImageWrite.h>
#import <GWPlatform/GWWindowServer.h>
#include <sys/stat.h>
#include <unistd.h>

const NSTimeInterval GWSpringFlashStep = 0.06;
const CGFloat GWDragPictureMargin = 4;

static const NSTimeInterval SpringDefaultDelay = 0.5;
static const NSTimeInterval SpringShortestDelay = 0.1;
static const NSTimeInterval SpringLongestDelay = 2.0;
static const NSUInteger BindingPathSpace = 1024;

#pragma mark - Rename questions

NSString *GWNameExtension(NSString *name)
{
  NSRange dot = [name rangeOfString:@"." options:NSBackwardsSearch];
  if (dot.location == NSNotFound || dot.location == 0 || NSMaxRange(dot) == [name length]) {
    return @"";
  }
  return [name substringFromIndex:NSMaxRange(dot)];
}

GWRenameQuestion GWRenameQuestionsFor(NSString *oldName, NSString *newName, BOOL plainFolder)
{
  GWRenameQuestion questions = GWRenameQuestionNone;
  if ([newName hasPrefix:@"."] && ![oldName hasPrefix:@"."]) {
    questions |= GWRenameQuestionHidden;
  }
  NSString *before = GWNameExtension(oldName);
  NSString *after = GWNameExtension(newName);
  if (plainFolder) {
    /* The folder may then appear as one file of that kind. */
    if ([before length] == 0 && [after length] > 0) {
      questions |= GWRenameQuestionFolderExtension;
    }
  }
  else if ([before length] > 0 && ![before isEqualToString:after]) {
    questions |= GWRenameQuestionExtension;
  }
  return questions;
}

NSString *GWNameWithExtension(NSString *name, NSString *extension)
{
  NSString *current = GWNameExtension(name);
  NSString *base =
      [current length] > 0 ? [name substringToIndex:[name length] - [current length] - 1] : name;
  return [extension length] > 0 ? [NSString stringWithFormat:@"%@.%@", base, extension] : base;
}

NSTimeInterval GWRenameClickDelay(NSTimeInterval toolkitInterval)
{
  return toolkitInterval > 0 ? toolkitInterval : 0.5;
}

#pragma mark - Spring-loading

BOOL GWSpringEnabledFromValue(id value)
{
  return ![value respondsToSelector:@selector(boolValue)] || [value boolValue];
}

NSTimeInterval GWSpringDelayFromValue(id value)
{
  if ([value isKindOfClass:[NSString class]]) {
    NSScanner *scanner = [NSScanner scannerWithString:value];
    double number = 0;
    if (![scanner scanDouble:&number] || ![scanner isAtEnd]) {
      return SpringDefaultDelay;
    }
    value = [NSNumber numberWithDouble:number];
  }
  if (![value isKindOfClass:[NSNumber class]]) {
    return SpringDefaultDelay;
  }
  return MIN(MAX([value doubleValue], SpringShortestDelay), SpringLongestDelay);
}

BOOL GWSpringFlashHighlighted(NSUInteger step)
{
  return (step % 2) == 1;
}

BOOL GWSpringPathIsDragged(NSString *folder, NSArray *dragged)
{
  for (NSString *path in dragged) {
    if ([folder isEqualToString:path] ||
        [folder hasPrefix:[path hasSuffix:@"/"] ? path : [path stringByAppendingString:@"/"]]) {
      return YES;
    }
  }
  return NO;
}

BOOL GWDragStaysInFolder(NSArray *paths, NSString *folder)
{
  if ([paths count] == 0) {
    return NO;
  }
  NSString *standard = [folder stringByStandardizingPath];
  for (NSString *path in paths) {
    if (![[[path stringByDeletingLastPathComponent] stringByStandardizingPath]
            isEqualToString:standard]) {
      return NO;
    }
  }
  return YES;
}

#pragma mark - Drops

BOOL GWPathIsWritable(NSString *folder)
{
  return access([folder fileSystemRepresentation], W_OK) == 0;
}

static BOOL SameDevice(NSString *a, NSString *b)
{
  struct stat sa, sb;
  return stat([a fileSystemRepresentation], &sa) == 0 &&
         stat([b fileSystemRepresentation], &sb) == 0 && sa.st_dev == sb.st_dev;
}

BOOL GWPathIsMountPoint(NSString *path, NSArray *entries)
{
  NSString *standard = [path stringByStandardizingPath];
  for (GWMountEntry *entry in entries) {
    if ([entry.mountPoint isEqualToString:standard]) {
      return YES;
    }
  }
  return NO;
}

BOOL GWPathsAreAllMountPoints(NSArray *paths, NSArray *entries)
{
  for (NSString *path in paths) {
    if (!GWPathIsMountPoint(path, entries)) {
      return NO;
    }
  }
  return [paths count] > 0;
}

NSArray *GWMountsOfDragSession(NSInteger sequence)
{
  static NSInteger heldSequence = -1;
  static NSArray *held;
  if (held == nil || sequence != heldSequence) {
    held = [GWMountEntry currentEntries];
    heldSequence = sequence;
  }
  return held;
}

static NSDragOperation ComputeDropOperation(NSArray *paths, NSString *destination,
                                            NSUInteger modifiers, BOOL destinationIsTrash,
                                            NSArray *mounts)
{
  BOOL folder = NO;
  if ([paths count] == 0 ||
      ![[NSFileManager defaultManager] fileExistsAtPath:destination isDirectory:&folder] ||
      !folder || !GWFolderTakesItems(destination) || GWSpringPathIsDragged(destination, paths)) {
    return NSDragOperationNone;
  }
  BOOL canLeave = YES;
  for (NSString *path in paths) {
    if (GWPathIsMountPoint(path, mounts)) {
      return NSDragOperationNone;
    }
    NSString *parent = [path stringByDeletingLastPathComponent];
    if ([parent isEqualToString:destination]) {
      return NSDragOperationNone;
    }
    canLeave = canLeave && GWPathIsWritable(parent) && SameDevice(parent, destination);
  }
  if (destinationIsTrash) {
    return NSDragOperationMove;
  }
  if ((modifiers & NSCommandKeyMask) && (modifiers & NSAlternateKeyMask)) {
    /* Command-Option makes aliases (S-ALIAS-203); Generic tells the drop
     * apart from a Command link. */
    return NSDragOperationLink | NSDragOperationGeneric;
  }
  if (modifiers & NSCommandKeyMask) {
    return NSDragOperationLink;
  }
  return ((modifiers & NSAlternateKeyMask) || !canLeave) ? NSDragOperationCopy
                                                         : NSDragOperationMove;
}

NSDragOperation GWFolderDropOperation(NSArray *paths, NSString *destination, NSUInteger modifiers,
                                      BOOL destinationIsTrash, NSArray *mounts)
{
  /* A drag asks on every pointer motion.  mounts is read once per drag
   * session, so it names the session: the same question within it gets the
   * same answer without looking at the disks again. */
  static NSArray *asked;
  static NSDragOperation answer;
  static id askedMounts;
  NSArray *question = @[ paths ?: @[], destination ?: @"", @(modifiers), @(destinationIsTrash) ];
  if (mounts != askedMounts || ![question isEqualToArray:asked]) {
    askedMounts = mounts;
    asked = question;
    answer = ComputeDropOperation(paths, destination, modifiers, destinationIsTrash, mounts);
  }
  return answer;
}

BOOL GWDropWritesImage(NSArray *paths, NSString *destination, NSUInteger modifiers, NSArray *mounts)
{
  return [paths count] == 1 && !(modifiers & (NSAlternateKeyMask | NSCommandKeyMask)) &&
         GWIsDiskImagePath([paths firstObject]) && ![destination isEqualToString:@"/"] &&
         GWPathIsMountPoint(destination, mounts);
}

#pragma mark - Volumes

NSString *GWRemovalWarningText(NSString *name)
{
  return [NSString
      stringWithFormat:GWLocalized(@"\"%@\" was removed without being ejected first.\n\nAlways "
                                   @"eject removable volumes before unplugging them to prevent "
                                   @"data loss and avoid crashes.",
                                   @"alert"),
                       name];
}

NSString *GWRootEjectRefusalText(NSString *name)
{
  return [NSString
      stringWithFormat:GWLocalized(@"\"%@\" cannot be ejected, because the system runs from it.",
                                   @"alert"),
                       name];
}

NSUInteger GWDragModifiers(NSDragOperation sourceMask, BOOL commandDown)
{
  if (sourceMask == NSDragOperationCopy) {
    return NSAlternateKeyMask | (commandDown ? NSCommandKeyMask : 0);
  }
  if (sourceMask == NSDragOperationGeneric) {
    return NSCommandKeyMask;
  }
  return sourceMask == NSDragOperationLink ? NSControlKeyMask : 0;
}

NSDragOperation GWDragAnswer(NSDragOperation operation, NSDragOperation sourceMask)
{
  if (operation == NSDragOperationNone) {
    return NSDragOperationNone;
  }
  return (operation & sourceMask) != 0 ? (operation & sourceMask) : sourceMask;
}

NSUInteger GWModifiersOfDrag(id<NSDraggingInfo> info)
{
  if ([info draggingSource] == nil) {
    return [[NSApp currentEvent] modifierFlags];
  }
  NSDragOperation mask = [info draggingSourceOperationMask];
  return GWDragModifiers(mask, mask == NSDragOperationCopy &&
                                   [[GWWindowServer sharedServer] commandKeyIsDown]);
}

NSDragOperation GWAnswerForDrag(id<NSDraggingInfo> info, NSDragOperation operation)
{
  if ([info draggingSource] == nil) {
    return operation;
  }
  return GWDragAnswer(operation, [info draggingSourceOperationMask]);
}

#pragma mark - Drag picture

NSRect GWDragPictureFrame(NSArray *iconRects, CGFloat margin)
{
  NSRect frame = NSZeroRect;
  for (NSValue *value in iconRects) {
    frame = NSIsEmptyRect(frame) ? [value rectValue] : NSUnionRect(frame, [value rectValue]);
  }
  return NSIsEmptyRect(frame) ? NSZeroRect : NSInsetRect(frame, -margin, -margin);
}

#pragma mark - Dock label

NSRect GWDockLabelBox(NSRect tile, NSSize size, GWScreenEdge edge, NSRect screen, CGFloat gap)
{
  NSRect box = NSMakeRect(NSMidX(tile) - size.width / 2, NSMidY(tile) - size.height / 2, size.width,
                          size.height);
  switch (edge) {
    case GWScreenEdgeBottom:
      box.origin.y = NSMaxY(tile) + gap;
      break;
    case GWScreenEdgeTop:
      box.origin.y = NSMinY(tile) - gap - size.height;
      break;
    case GWScreenEdgeLeft:
      box.origin.x = NSMaxX(tile) + gap;
      break;
    case GWScreenEdgeRight:
      box.origin.x = NSMinX(tile) - gap - size.width;
      break;
  }
  box.origin.x = MAX(NSMinX(screen), MIN(NSMinX(box), NSMaxX(screen) - size.width));
  box.origin.y = MAX(NSMinY(screen), MIN(NSMinY(box), NSMaxY(screen) - size.height));
  return box;
}

#pragma mark - Open With

NSData *GWApplicationBindingResource(NSString *applicationPath)
{
  const char *utf8 = [applicationPath UTF8String];
  size_t length = utf8 != NULL ? strlen(utf8) : 0;
  if (length == 0 || length >= BindingPathSpace) {
    return nil;
  }
  NSMutableData *data = [NSMutableData dataWithLength:4 + BindingPathSpace];
  unsigned char *bytes = [data mutableBytes];
  bytes[0] = (unsigned char)(length >> 24);
  bytes[1] = (unsigned char)(length >> 16);
  bytes[2] = (unsigned char)(length >> 8);
  bytes[3] = (unsigned char)length;
  memcpy(bytes + 4, utf8, length);
  return data;
}

NSString *GWApplicationInBindingResource(NSData *resource)
{
  const unsigned char *bytes = [resource bytes];
  if ([resource length] < 4) {
    return nil;
  }
  NSUInteger length = ((NSUInteger)bytes[0] << 24) | ((NSUInteger)bytes[1] << 16) |
                      ((NSUInteger)bytes[2] << 8) | bytes[3];
  if (length == 0 || length > BindingPathSpace || length > [resource length] - 4) {
    return nil;
  }
  NSString *path = [[NSString alloc] initWithBytes:bytes + 4
                                            length:length
                                          encoding:NSUTF8StringEncoding];
#if !__has_feature(objc_arc)
  [path autorelease];
#endif
  return path;
}

NSArray *GWOpenWithOrder(NSArray *names, NSString *defaultName)
{
  NSMutableArray *others = [NSMutableArray array];
  for (NSString *name in names) {
    if (![name isEqualToString:defaultName] && ![others containsObject:name]) {
      [others addObject:name];
    }
  }
  [others sortUsingSelector:@selector(caseInsensitiveCompare:)];
  if ([defaultName length] > 0) {
    [others insertObject:defaultName atIndex:0];
  }
  return others;
}

NSString *GWOpenWithMenuTitle(NSString *name)
{
  return [[name pathExtension] isEqualToString:@"app"] ? [name stringByDeletingPathExtension]
                                                       : name;
}

NSArray *GWOpenWithCommonNames(NSArray *common, NSArray *names)
{
  /* One set lookup per name; a predicate walked the list once for each. */
  NSSet *allowed = [NSSet setWithArray:names];
  NSMutableArray *kept = [NSMutableArray arrayWithCapacity:[common count]];
  for (NSString *name in common) {
    if ([allowed containsObject:name]) {
      [kept addObject:name];
    }
  }
  return kept;
}

NSArray *GWUniqueStandardPaths(NSArray *paths)
{
  /* Each path is looked up in a set: searching the list built so far made
   * this quadratic, which a selection of ten thousand items felt. */
  NSMutableArray *unique = [NSMutableArray arrayWithCapacity:[paths count]];
  NSMutableSet *seen = [NSMutableSet setWithCapacity:[paths count]];
  for (id path in paths) {
    if (![path isKindOfClass:[NSString class]] || ![path isAbsolutePath]) {
      continue;
    }
    NSString *standard = [path stringByStandardizingPath];
    if (![seen containsObject:standard]) {
      [seen addObject:standard];
      [unique addObject:standard];
    }
  }
  return unique;
}

NSDictionary *GWAppForExtensionUserInfo(NSString *application, NSArray *extensions)
{
  return [NSDictionary dictionaryWithObjectsAndKeys:application, @"app", extensions, @"exts",
                                                    [NSNumber numberWithInt:getpid()],
                                                    GWSettingsSenderKey, nil];
}

@implementation GWRebuildGate {
  BOOL _running;
  BOOL _again;
}

- (BOOL)requestRun
{
  if (_running) {
    _again = YES;
    return NO;
  }
  _running = YES;
  return YES;
}

- (BOOL)runFinished
{
  BOOL again = _again;
  _again = NO;
  _running = again;
  return again;
}

@end

BOOL GWApplicationListStale(NSString *registeredPath, NSString *path, NSDate *infoPlistDate,
                            NSDate *lastRebuild)
{
  if (![registeredPath isEqualToString:path]) {
    return YES;
  }
  return infoPlistDate != nil &&
         (lastRebuild == nil || [infoPlistDate compare:lastRebuild] == NSOrderedDescending);
}

/* Whether the application at app says it opens the file at path: one that
 * declares no kinds takes no files, and a file without an extension is
 * plain text. */
static BOOL ApplicationTakes(NSString *app, NSString *path)
{
  NSDictionary *info = [[NSBundle bundleWithPath:app] infoDictionary];
  NSString *extension = [[path pathExtension] lowercaseString];
  if ([extension length] == 0) {
    extension = @"txt";
  }
  NSMutableArray *kinds = [NSMutableArray array];
  for (NSString *key in @[ @"NSTypes", @"CFBundleDocumentTypes" ]) {
    for (NSDictionary *type in [info objectForKey:key]) {
      [kinds addObjectsFromArray:[type objectForKey:@"NSUnixExtensions"]];
      [kinds addObjectsFromArray:[type objectForKey:@"CFBundleTypeExtensions"]];
    }
  }
  for (NSString *kind in kinds) {
    if ([kind isEqualToString:@"*"] || [[kind lowercaseString] isEqualToString:extension]) {
      return YES;
    }
  }
  return NO;
}

BOOL GWApplicationTakesDroppedPaths(NSString *application, NSArray *paths, NSUInteger modifiers)
{
  /* Command and Option together try it anyway. */
  NSUInteger both = NSCommandKeyMask | NSAlternateKeyMask;
  BOOL forced = (modifiers & both) == both;
  for (NSString *path in paths) {
    BOOL folder = NO;
    [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder];
    /* A folder is no document; a package other than an application is. */
    BOOL document =
        !folder || (GWPathIsPackage(path) && ![[path pathExtension] isEqualToString:@"app"]);
    if (!document || !(forced || (application != nil && ApplicationTakes(application, path)))) {
      return NO;
    }
  }
  return [paths count] > 0;
}
