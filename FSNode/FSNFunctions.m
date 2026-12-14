/* FSNFunctions.m
 *  
 * Copyright (C) 2004-2024 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale
 *         Riccardo Mottola <rm@gnu.org>
 * Date: March 2004
 *
 * This file is part of the GNUstep FSNode framework
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 * 
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 * 
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
 */

#include <math.h>
#include <sys/stat.h>
#include <unistd.h>
#ifdef __GLIBC__
#include <malloc.h>
#endif

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GNUstepBase/GNUstep.h>
#import "FSNFunctions.h"
#import "FSNBitmap.h"
#import "FSNAliasIcon.h"
#import "GSFileMetadata.h"
#import <GNUstepGUI/GSTheme.h>
#import "FSNSelectionModel.h"
#import "FSNAlias.h"
#import "FSNodeRep.h"
#import "FSNode.h"

#import "GWFileSystemPath.h"

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#endif

static GSFilenameExtensionDisplayMode _displayModeCache = -1;

/* The mode as the defaults have it.  The first reading and every later poll
 * must come from the same place: a poll that read only the user's own
 * NSGlobalDomain file missed a system-wide setting the first reading had
 * seen, so every label changed a moment after launch. */
static GSFilenameExtensionDisplayMode modeFromDefaults(void)
{
  NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
  id val;
  NSInteger mode;

  /* Picks up a change the Workspace preferences wrote from another
   * process. */
  [defs synchronize];
  val = [defs objectForKey: @"GSFilenameExtensionDisplayMode"];
  mode = (val != nil) ? [val integerValue] : GSFilenameExtensionHidePackageExtensions;

  if (mode < GSFilenameExtensionDisplayAll || mode > GSFilenameExtensionHideAll)
    mode = GSFilenameExtensionHidePackageExtensions;

  return (GSFilenameExtensionDisplayMode)mode;
}

static void pollDefaults(void)
{
  GSFilenameExtensionDisplayMode mode = modeFromDefaults();

  if (_displayModeCache == -1) {
    _displayModeCache = mode;
  } else if (_displayModeCache != mode) {
    NSLog(@"GSExt: mode changed from %ld to %ld", (long)_displayModeCache, (long)mode);
    _displayModeCache = mode;
    [[NSNotificationCenter defaultCenter]
      postNotificationName: NSUserDefaultsDidChangeNotification
                    object: [NSUserDefaults standardUserDefaults]];
  }
}

static void ensureDisplayModeObserver(void)
{
  static BOOL observerScheduled = NO;

  if (observerScheduled == NO)
    {
      observerScheduled = YES;
      /* Poll the defaults plist for an external change of the display mode
       * preference (e.g. written by the Workspace prefs panel).  A repeating
       * timer on the main run loop replaces the old libdispatch source, so
       * FSNode keeps no dependency on libdispatch/GCD. */
      [NSTimer scheduledTimerWithTimeInterval: 2.0
                                      repeats: YES
                                        block: ^(NSTimer *timer) {
                                          pollDefaults();
                                        }];
    }
}

static NSSet *packageExtensions(void)
{
  static NSSet *exts = nil;
  if (exts == nil) {
    exts = [[NSSet alloc] initWithObjects:
      @"app", @"bundle", @"framework", @"plugin",
      @"prefPane", @"service", @"wdgt", @"qlgenerator",
      @"kext", @"xpc", @"ideplugin", @"metalsplugin",
      nil];
  }
  return exts;
}

BOOL
GSFilenameExtensionIsNumeric(NSString *ext)
{
  /* -invertedSet copies the whole Unicode bitmap, some 139 KB, so building it
     per call costs that much per directory entry while a folder loads. */
  static NSCharacterSet *nonDigits = nil;

  if ([ext length] == 0) {
    return NO;
  }
  if (nonDigits == nil) {
    nonDigits = [[[NSCharacterSet decimalDigitCharacterSet] invertedSet] retain];
  }
  return ([ext rangeOfCharacterFromSet: nonDigits].location == NSNotFound);
}

GSFilenameExtensionDisplayMode
GSCurrentExtensionDisplayMode(void)
{
  ensureDisplayModeObserver();
  if (_displayModeCache == -1) {
    _displayModeCache = modeFromDefaults();
  }
  return _displayModeCache;
}

BOOL
GSExtensionIsPackageExtension(NSString *extension)
{
  if ([extension length] == 0) {
    return NO;
  }
  return [packageExtensions() containsObject: [extension lowercaseString]];
}

NSString *
GSDisplayNameForFilename(NSString *filename, GSFilenameExtensionDisplayMode mode)
{
  if ([filename length] == 0 || [filename hasPrefix: @"."]) {
    return filename;
  }
  if (mode == GSFilenameExtensionDisplayAll) {
    return filename;
  }
  if (mode == GSFilenameExtensionHidePackageExtensions) {
    NSString *ext = [filename pathExtension];
    if ([ext length] > 0 && GSExtensionIsPackageExtension(ext) && !GSFilenameExtensionIsNumeric(ext)) {
      NSString *stripped = [filename substringToIndex: [filename length] - [ext length] - 1];
      if ([stripped length] > 0) {
        return stripped;
      }
    }
    return filename;
  }
  // GSFilenameExtensionHideAll
  {
    static NSSet *compoundExts = nil;
    if (compoundExts == nil) {
      compoundExts = [[NSSet alloc] initWithObjects:
        @"tar.gz", @"tar.bz2", @"tar.xz", @"tar.lz",
        @"tar.lzma", @"tar.zst", @"tar.Z",
        @"user.js", nil];
    }
    for (NSString *cext in compoundExts) {
      /* The dot in front of the extension belongs to it, so cut one more
         character; otherwise the name is shown with a trailing dot. */
      NSUInteger keep;

      if ([filename length] <= [cext length] + 1) {
        continue;
      }
      keep = [filename length] - [cext length] - 1;
      if ([filename characterAtIndex: keep] == '.'
          && [[filename substringFromIndex: keep + 1] isEqualToString: cext]) {
        return [filename substringToIndex: keep];
      }
    }
    NSString *ext = [filename pathExtension];
    if ([ext length] > 0 && !GSFilenameExtensionIsNumeric(ext)) {
      return [filename substringToIndex: [filename length] - [ext length] - 1];
    }
  }
  return filename;
}

NSString *
GSDisplayNameForFilenameHidingExtension(NSString *filename, GSFilenameExtensionDisplayMode mode, BOOL extensionHidden)
{
  NSString *shown = GSDisplayNameForFilename(filename, mode);

  /* Only when the global mode left the name alone: it may already have cut
   * the extension, and cutting a second one would eat the base name. */
  if (extensionHidden && mode != GSFilenameExtensionDisplayAll
      && [shown isEqualToString: filename]) {
    NSString *stripped = [filename stringByDeletingPathExtension];

    if ([stripped length] > 0 && [filename hasPrefix: @"."] == NO) {
      return stripped;
    }
  }
  return shown;
}

NSString *
GSRenamedFilename(NSString *editedText, NSString *currentName, GSFilenameExtensionDisplayMode mode)
{
  NSString *hiddenExt = GSFilenameHiddenExtension(currentName, mode);
  NSString *newName = editedText;

  if ([editedText isEqualToString: GSDisplayNameForFilename(currentName, mode)]) {
    return nil;
  }
  if ([hiddenExt length] > 0 && [editedText rangeOfString: @"."].location == NSNotFound) {
    newName = [editedText stringByAppendingString: hiddenExt];
  }
  return [newName isEqualToString: currentName] ? nil : newName;
}

NSString *
GSFilenameHiddenExtension(NSString *filename, GSFilenameExtensionDisplayMode mode)
{
  if ([filename length] == 0 || [filename hasPrefix: @"."]) {
    return @"";
  }
  if (mode == GSFilenameExtensionDisplayAll) {
    return @"";
  }
  if (mode == GSFilenameExtensionHidePackageExtensions) {
    NSString *ext = [filename pathExtension];
    if ([ext length] > 0 && GSExtensionIsPackageExtension(ext) && !GSFilenameExtensionIsNumeric(ext)) {
      return [@"." stringByAppendingString: ext];
    }
    return @"";
  }
  // GSFilenameExtensionHideAll
  {
    static NSSet *compoundExts = nil;
    if (compoundExts == nil) {
      compoundExts = [[NSSet alloc] initWithObjects:
        @"tar.gz", @"tar.bz2", @"tar.xz", @"tar.lz",
        @"tar.lzma", @"tar.zst", @"tar.Z",
        @"user.js", nil];
    }
    for (NSString *cext in compoundExts) {
      if ([filename hasSuffix: @"."] == NO && [filename length] > [cext length]
          && [[filename substringFromIndex: [filename length] - [cext length]] isEqualToString: cext]) {
        return cext;
      }
    }
    NSString *ext = [filename pathExtension];
    if ([ext length] > 0 && !GSFilenameExtensionIsNumeric(ext)) {
      return [@"." stringByAppendingString: ext];
    }
  }
  return @"";
}

NSString *path_separator(void)
{
  static NSString *separator = nil;

  if (separator == nil) {
    #if defined(__MINGW32__)
      separator = @"\\";	
    #else
      separator = @"/";	
    #endif
  }

  return separator;
}

/*
 * p1 is parent of p2
 */
BOOL isSubpathOfPath(NSString *p1, NSString *p2)
{
  /* The parent must end at a path separator inside p2: a sibling whose
   * name merely starts with the parent's name ("/Users/foobar" next to
   * "/Users/foo") is not inside it, and neither is a same-named folder
   * further down under such a sibling. */
  NSString *prefix = [p1 hasSuffix: path_separator()]
                       ? p1 : [p1 stringByAppendingString: path_separator()];

  if ([p2 length] <= [prefix length]) {
    return NO;
  }
  return [p2 hasPrefix: prefix];
}

BOOL isDotFile(NSString *path)
{
  NSString *component;

  for (component in [path pathComponents])
    {
      if ([component hasPrefix: @"."])
        {
          return YES;
        }
    }
  return NO;
}

BOOL FSNLockDistributedLock(NSDistributedLock *lock)
{
  static const NSTimeInterval staleAge = 20.0;
  static const unsigned retries = 10;
  unsigned attempt;

  if ([lock tryLock])
    {
      return YES;
    }
  if ([[lock lockDate] timeIntervalSinceNow] < -staleAge)
    {
      /* Another process may break or retake it first; the retries below
       * settle who holds it. */
      NS_DURING
        {
          [lock breakLock];
        }
      NS_HANDLER
        {
        }
      NS_ENDHANDLER
    }
  for (attempt = 0; attempt < retries; attempt++)
    {
      if ([lock tryLock])
        {
          return YES;
        }
      usleep(100000);
    }
  return NO;
}

NSArray *FSNBundlesWithExtension(NSString *extension, NSString *directory)
{
  NSMutableArray *bundles = [NSMutableArray array];
  NSString *name;

  for (name in [[NSFileManager defaultManager] directoryContentsAtPath: directory])
    {
      if ([[name pathExtension] isEqualToString: extension])
        {
          [bundles addObject: [directory stringByAppendingPathComponent: name]];
        }
    }
  return bundles;
}

NSArray *FSNLibraryBundlesWithExtension(NSString *extension)
{
  NSMutableArray *bundles = [NSMutableArray array];
  NSString *library;

  for (library in NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSAllDomainsMask, YES))
    {
      [bundles addObjectsFromArray:
        FSNBundlesWithExtension(extension, [library stringByAppendingPathComponent: @"Bundles"])];
    }
  return bundles;
}

BOOL pathsAreOnSameVolume(NSString *path1, NSString *path2)
{
  struct stat s1, s2;

  if (stat(GW_FSREP(path1), &s1) != 0) {
    return NO;
  }
  if (stat(GW_FSREP(path2), &s2) != 0) {
    return NO;
  }

  return (s1.st_dev == s2.st_dev);
}

/* The part of path below the folder firstpart, which must contain it. */
NSString *subtractFirstPartFromPath(NSString *path, NSString *firstpart)
{
  if ([path isEqual: firstpart]) {
    return path_separator();
  }
  NSString *prefix = [firstpart hasSuffix: path_separator()]
                       ? firstpart : [firstpart stringByAppendingString: path_separator()];

  return [path substringFromIndex: [prefix length]];
}

NSComparisonResult compareWithExtType(id r1, id r2, void *context)
{
  FSNInfoType t1 = [(id <FSNodeRep>)r1 nodeInfoShowType];
  FSNInfoType t2 = [(id <FSNodeRep>)r2 nodeInfoShowType];

  if (t1 == FSNInfoExtendedType) {
    if (t2 != FSNInfoExtendedType) {
      return NSOrderedDescending;
    }
  } else {
    if (t2 == FSNInfoExtendedType) {
      return NSOrderedAscending;
    }
  }

  return NSOrderedSame;
}

#define ONE_KB 1024LLU
#define ONE_MB (ONE_KB * ONE_KB)
#define ONE_GB (ONE_KB * ONE_MB)
#define ONE_TB (ONE_KB * ONE_GB)

NSString *sizeDescription(unsigned long long size)
{
  NSString *sizeStr;

  if (size == 1)
    sizeStr = @"1 byte";
  else if (size == 0)
    sizeStr = @"0 bytes";
  else if (size < (ONE_KB))
    sizeStr = [NSString stringWithFormat:@" %ld bytes", (long)size];
  else if (size < (ONE_MB))
    sizeStr = [NSString stringWithFormat:@" %3.2fKB", ((double)size / (double)(ONE_KB))];
  else if (size < (ONE_GB))
    sizeStr = [NSString stringWithFormat:@" %3.2fMB", ((double)size / (double)(ONE_MB))];
  else if (size < (ONE_TB))
    sizeStr = [NSString stringWithFormat:@" %3.2fGB", ((double)size / (double)(ONE_GB))];
  else
    sizeStr = [NSString stringWithFormat:@" %3.2fTB", ((double)size / (double)(ONE_TB))];

  return sizeStr;
}

static NSString *
FSNFinderString(NSString *key)
{
  return NSLocalizedStringFromTableInBundle (key, nil,
                                             [NSBundle bundleForClass: [FSNode class]], @"");
}

NSString *FSNFinderSizeDescription(unsigned long long bytes, NSString *decimalSeparator)
{
  static NSString *units[] = { @"KB", @"MB", @"GB", @"TB" };
  double value = (double)bytes / 1000.0;
  NSUInteger unit = 0;
  NSString *text;

  if (bytes == 0)
    return FSNFinderString (@"Zero bytes");
  if (bytes == 1)
    return FSNFinderString (@"1 byte");
  if (bytes < 1000ULL)
    return [NSString stringWithFormat: FSNFinderString (@"%lu bytes"), (unsigned long)bytes];

  while (value >= 1000.0 && unit < 3)
    {
      value /= 1000.0;
      unit++;
    }

  if (unit == 0)
    {
      text = [NSString stringWithFormat: @"%.0f", value];
    }
  else if (value < 9.95)
    {
      /* "1.0 MB" is written "1 MB". */
      text = [NSString stringWithFormat: @"%.1f", value];
      if ([text hasSuffix: @".0"])
        text = [text substringToIndex: [text length] - 2];
    }
  else
    {
      text = [NSString stringWithFormat: @"%.0f", floor (value + 0.5)];
    }

  if (decimalSeparator == nil)
    decimalSeparator = [[NSLocale currentLocale] objectForKey: NSLocaleDecimalSeparator];
  if (decimalSeparator && [decimalSeparator isEqualToString: @"."] == NO)
    text = [text stringByReplacingOccurrencesOfString: @"." withString: decimalSeparator];

  return [NSString stringWithFormat: @"%@ %@", text, units[unit]];
}

NSColor *FSNSelectionPlateColor(BOOL active)
{
  NSColor *color = [[GSTheme theme]
      colorNamed: (active ? @"highlightedTableRowBackgroundColor"
                          : @"inactiveHighlightedTableRowBackgroundColor")
           state: GSThemeNormalState];

  /* A theme without table colors has the system's selection colors. */
  if (color == nil)
    {
      color = active ? [NSColor selectedControlColor]
                     : [NSColor secondarySelectedControlColor];
    }
  return color;
}

NSColor *FSNSelectionPlateTextColor(BOOL active)
{
  NSColor *color = nil;

  if (active)
    {
      color = [[GSTheme theme] colorNamed: @"highlightedTableRowTextColor"
                                    state: GSThemeNormalState];
    }
  if (color == nil)
    {
      color = active ? [NSColor alternateSelectedControlTextColor] : [NSColor controlTextColor];
    }
  return color;
}

BOOL FSNSelectionIsActive(NSView *view)
{
  NSWindow *window = [view window];
  NSResponder *responder = [window firstResponder];

  if ([window isKeyWindow] == NO) {
    return NO;
  }
  /* While a row is renamed the field editor has the keys on the view's
   * behalf, and the view is its delegate. */
  if ([responder isKindOfClass: [NSText class]]) {
    return [(NSText *)responder delegate] == (id)view;
  }
  return responder == view;
}

/* One ellipsis character, as the classic desktop marks shortened text;
 * three periods would take more room and read as part of the name. */
static NSString *const FSNEllipsis = @"\u2026";

static BOOL
textFits(NSString *text, NSDictionary *attributes, CGFloat width)
{
  return [text sizeWithAttributes: attributes].width <= width;
}

NSString *FSNMiddleTruncatedString(NSString *text, NSDictionary *attributes, CGFloat width)
{
  NSUInteger length = [text length];
  NSUInteger headEnd;
  NSUInteger tailStart;
  BOOL fromTail = YES;

  if (length == 0 || textFits(text, attributes, width))
    {
      return text;
    }

  /* Characters go from both sides of the middle in turn, a composed
   * character (an accented letter, an emoji) always as a whole. */
  headEnd = [text rangeOfComposedCharacterSequenceAtIndex: length / 2].location;
  tailStart = headEnd;

  while (headEnd > 0 || tailStart < length)
    {
      NSString *cut;

      if ((fromTail && tailStart < length) || headEnd == 0)
        {
          tailStart = NSMaxRange([text rangeOfComposedCharacterSequenceAtIndex: tailStart]);
        }
      else
        {
          headEnd = [text rangeOfComposedCharacterSequenceAtIndex: headEnd - 1].location;
        }
      fromTail = !fromTail;

      cut = [NSString stringWithFormat: @"%@%@%@", [text substringToIndex: headEnd],
                      FSNEllipsis, [text substringFromIndex: tailStart]];
      if (textFits(cut, attributes, width))
        {
          return cut;
        }
    }

  return FSNEllipsis;
}

NSString *FSNEndTruncatedString(NSString *text, NSDictionary *attributes, CGFloat width)
{
  NSUInteger kept = [text length];

  if (kept == 0 || textFits(text, attributes, width))
    {
      return text;
    }

  while (kept > 0)
    {
      NSString *cut;

      kept = [text rangeOfComposedCharacterSequenceAtIndex: kept - 1].location;
      /* No space is left hanging before the ellipsis. */
      cut = [[[text substringToIndex: kept]
               stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]
              stringByAppendingString: FSNEllipsis];
      if (textFits(cut, attributes, width))
        {
          return cut;
        }
    }

  return FSNEllipsis;
}

NSArray *FSNTwoLineTitle(NSString *text, NSDictionary *attributes, CGFloat width)
{
  NSCharacterSet *breaks = [NSCharacterSet characterSetWithCharactersInString:@" -_"];
  NSCharacterSet *spaces = [NSCharacterSet whitespaceCharacterSet];
  NSUInteger length = [text length];
  NSMutableArray *ends;
  NSUInteger low = 0;
  NSUInteger high;
  NSUInteger full = 0;
  NSUInteger cut = 0;
  NSUInteger i = 0;
  NSString *first;
  NSString *second;

  if (length == 0 || textFits(text, attributes, width)) {
    return [NSArray arrayWithObject:text];
  }

  /* How much of the name fills the first line.  A longer start of a name
   * is never narrower, so it is searched for by halves: measuring lays the
   * text out, and doing it once per character made long names slow. */
  ends = [NSMutableArray array];
  while (i < length) {
    i = NSMaxRange([text rangeOfComposedCharacterSequenceAtIndex:i]);
    [ends addObject:[NSNumber numberWithUnsignedInteger:i]];
  }
  high = [ends count];
  while (low < high) {
    NSUInteger mid = (low + high) / 2;
    NSUInteger end = [[ends objectAtIndex:mid] unsignedIntegerValue];

    if (textFits([text substringToIndex:end], attributes, width)) {
      full = end;
      low = mid + 1;
    }
    else {
      high = mid;
    }
  }

  /* The last break within it; a space ends the line, a hyphen or an
   * underscore stays on it.  A space right after the full line still
   * ends it there. */
  for (i = 0; i < length && i <= full;) {
    NSUInteger next = NSMaxRange([text rangeOfComposedCharacterSequenceAtIndex:i]);
    unichar c = [text characterAtIndex:i];
    BOOL isBreak = (i > 0 && [breaks characterIsMember:c]);
    BOOL isSpace = [spaces characterIsMember:c];

    if (isBreak && isSpace) {
      cut = i;
    }
    else if (isBreak && next <= full) {
      cut = next;
    }
    i = next;
  }

  /* A first line that does not fit even one character still takes one,
   * so the name moves on. */
  if (cut == 0) {
    cut = (full > 0) ? full : NSMaxRange([text rangeOfComposedCharacterSequenceAtIndex:0]);
  }
  first = [[text substringToIndex:cut] stringByTrimmingCharactersInSet:spaces];
  second = [[text substringFromIndex:cut] stringByTrimmingCharactersInSet:spaces];
  return [NSArray arrayWithObjects:first, FSNMiddleTruncatedString(second, attributes, width), nil];
}

NSBezierPath *FSNPlatePath(NSRect r, NSUInteger square)
{
  CGFloat radius = MIN(NSHeight(r), NSWidth(r)) / 2;
  CGFloat bl = (square & FSNPlateBottomLeft) ? 0 : radius;
  CGFloat br = (square & FSNPlateBottomRight) ? 0 : radius;
  CGFloat tr = (square & FSNPlateTopRight) ? 0 : radius;
  CGFloat tl = (square & FSNPlateTopLeft) ? 0 : radius;
  NSBezierPath *path = [NSBezierPath bezierPath];

  [path moveToPoint:NSMakePoint(NSMinX(r) + bl, NSMinY(r))];
  [path lineToPoint:NSMakePoint(NSMaxX(r) - br, NSMinY(r))];
  if (br > 0) {
    [path appendBezierPathWithArcWithCenter:NSMakePoint(NSMaxX(r) - br, NSMinY(r) + br)
                                     radius:br
                                 startAngle:270
                                   endAngle:360];
  }
  [path lineToPoint:NSMakePoint(NSMaxX(r), NSMaxY(r) - tr)];
  if (tr > 0) {
    [path appendBezierPathWithArcWithCenter:NSMakePoint(NSMaxX(r) - tr, NSMaxY(r) - tr)
                                     radius:tr
                                 startAngle:0
                                   endAngle:90];
  }
  [path lineToPoint:NSMakePoint(NSMinX(r) + tl, NSMaxY(r))];
  if (tl > 0) {
    [path appendBezierPathWithArcWithCenter:NSMakePoint(NSMinX(r) + tl, NSMaxY(r) - tl)
                                     radius:tl
                                 startAngle:90
                                   endAngle:180];
  }
  [path lineToPoint:NSMakePoint(NSMinX(r), NSMinY(r) + bl)];
  if (bl > 0) {
    [path appendBezierPathWithArcWithCenter:NSMakePoint(NSMinX(r) + bl, NSMinY(r) + bl)
                                     radius:bl
                                 startAngle:180
                                   endAngle:270];
  }
  [path closePath];
  return path;
}

NSUInteger FSNPlateSquareCorners(NSRect plate, NSRect other, BOOL otherIsBelow)
{
  /* Past the other plate by less than a rounded end, a round corner would
   * leave a notch where the two meet. */
  CGFloat reach = MIN(NSHeight(plate), NSWidth(plate)) / 2;
  NSUInteger square = 0;

  if (NSMinX(plate) > NSMinX(other) - reach && NSMinX(plate) < NSMaxX(other)) {
    square |= otherIsBelow ? FSNPlateBottomLeft : FSNPlateTopLeft;
  }
  if (NSMaxX(plate) < NSMaxX(other) + reach && NSMaxX(plate) > NSMinX(other)) {
    square |= otherIsBelow ? FSNPlateBottomRight : FSNPlateTopRight;
  }
  return square;
}

CGFloat FSNNamePlatePadding(CGFloat lineHeight)
{
  return floor(lineHeight * 0.3);
}

CGFloat FSNWrappedLinePitch(NSFont *font)
{
  return ceil([font pointSize] * 1.2);
}

NSString *FSNGroupedInteger(long long number, NSString *groupingSeparator)
{
  NSMutableString *digits = [[[NSString stringWithFormat: @"%lld", number < 0 ? -number : number]
                               mutableCopy] autorelease];
  NSInteger i;

  if (groupingSeparator == nil)
    groupingSeparator = [[NSLocale currentLocale] objectForKey: NSLocaleGroupingSeparator];
  if (groupingSeparator == nil)
    groupingSeparator = @"";

  for (i = (NSInteger)[digits length] - 3; i > 0; i -= 3)
    [digits insertString: groupingSeparator atIndex: i];
  return number < 0 ? [@"-" stringByAppendingString: digits] : digits;
}

unsigned long long FSNAllocatedSizeOfPath(NSString *path)
{
#ifdef _WIN32
  /* Windows has no st_blocks; the compressed size is what the file takes on
   * its disk (smaller for compressed and sparse files). */
  DWORD high = 0;
  DWORD low = GetCompressedFileSizeW ((const wchar_t *)[path fileSystemRepresentation], &high);

  if (low == INVALID_FILE_SIZE && GetLastError () != NO_ERROR)
    return 0;
  return ((unsigned long long)high << 32) | low;
#else
  struct stat st;

  if (lstat ([path fileSystemRepresentation], &st) != 0)
    return 0;
  return (unsigned long long)st.st_blocks * 512ULL;
#endif
}

BOOL FSNOperationSelectsArrivals(NSString *operation)
{
  return [operation isEqual: NSWorkspaceCopyOperation]
         || [operation isEqual: NSWorkspaceMoveOperation]
         || [operation isEqual: NSWorkspaceLinkOperation]
         || [operation isEqual: NSWorkspaceDuplicateOperation]
         || [operation isEqual: FSNWorkspaceCreateAliasOperation]
         || [operation isEqual: @"WorkspaceRecycleOutOperation"]
         || FSNOperationNamesArrival (operation);
}

BOOL FSNOperationNamesArrival(NSString *operation)
{
  return [operation isEqual: @"WorkspaceCreateDirOperation"]
         || [operation isEqual: @"WorkspaceCreateFileOperation"];
}

BOOL FSNOperationRemovesFromSource(NSString *operation)
{
  return [operation isEqual: NSWorkspaceMoveOperation]
         || [operation isEqual: NSWorkspaceDestroyOperation]
         || [operation isEqual: NSWorkspaceRecycleOperation]
         || [operation isEqual: @"WorkspaceRecycleOutOperation"]
         || [operation isEqual: @"WorkspaceRenameOperation"]
         || [operation isEqual: @"WorkspaceemptyTrashOperation"];
}

BOOL FSNOperationAddsToDestination(NSString *operation)
{
  return [operation isEqual: NSWorkspaceMoveOperation]
         || [operation isEqual: NSWorkspaceCopyOperation]
         || [operation isEqual: NSWorkspaceLinkOperation]
         || [operation isEqual: NSWorkspaceDuplicateOperation]
         || [operation isEqual: FSNWorkspaceCreateAliasOperation]
         || [operation isEqual: NSWorkspaceRecycleOperation]
         || [operation isEqual: @"WorkspaceRecycleOutOperation"]
         || [operation isEqual: @"WorkspaceRenameOperation"]
         || [operation isEqual: @"WorkspaceCreateDirOperation"]
         || [operation isEqual: @"WorkspaceCreateFileOperation"];
}

BOOL FSNOperationChangesInFolder(NSDictionary *info, NSString *folder,
                                 NSArray **removed, NSArray **arrived)
{
  NSString *operation = [info objectForKey: @"operation"];
  NSString *source = [info objectForKey: @"source"];
  NSString *destination = [info objectForKey: @"destination"];
  NSArray *files = [info objectForKey: @"files"];
  NSArray *removedFiles = files;
  NSArray *arrivedFiles = files;

  if ([operation isEqual: @"WorkspaceRenameOperation"])
    {
      removedFiles = [NSArray arrayWithObject: [source lastPathComponent]];
      arrivedFiles = [NSArray arrayWithObject: [destination lastPathComponent]];
      source = [source stringByDeletingLastPathComponent];
      destination = [destination stringByDeletingLastPathComponent];
    }
  else if ([operation isEqual: NSWorkspaceRecycleOperation])
    {
      /* The trash can give an item a new name; "files" has those. */
      removedFiles = [info objectForKey: @"origfiles"];
    }

  *removed = ([folder isEqual: source] && FSNOperationRemovesFromSource (operation)
              && removedFiles != nil) ? removedFiles : [NSArray array];
  *arrived = ([folder isEqual: destination] && FSNOperationAddsToDestination (operation)
              && arrivedFiles != nil) ? arrivedFiles : [NSArray array];
  return [folder isEqual: source] || [folder isEqual: destination];
}

NSPoint FSNScrollPositionOfView(NSView *view)
{
  NSRect visible = [view visibleRect];
  NSRect all = [view bounds];

  return NSMakePoint (NSMinX (visible) - NSMinX (all),
                      [view isFlipped] ? NSMinY (visible) - NSMinY (all)
                                       : NSMaxY (all) - NSMaxY (visible));
}

void FSNScrollViewToPosition(NSView *view, NSPoint position)
{
  NSScrollView *scroll = [view enclosingScrollView];
  NSClipView *clip = [scroll contentView];
  NSRect all = [view bounds];
  NSSize visible = [clip bounds].size;
  CGFloat x, top, y;

  if (clip == nil)
    {
      return;
    }
  x = MIN (MAX (position.x, 0), MAX (NSWidth (all) - visible.width, 0));
  top = MIN (MAX (position.y, 0), MAX (NSHeight (all) - visible.height, 0));
  y = [view isFlipped] ? NSMinY (all) + top : NSMaxY (all) - top - visible.height;
  [clip scrollToPoint: [clip constrainScrollPoint: NSMakePoint (NSMinX (all) + x, y)]];
  [scroll reflectScrolledClipView: clip];
}

NSString *FSNUnusedName(NSString *name, NSString *folder)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *candidate = name;
  NSUInteger number = 1;

  /* Not following links: a dangling one still takes its name. */
  while ([fm fileAttributesAtPath: [folder stringByAppendingPathComponent: candidate]
                     traverseLink: NO] != nil)
    {
      number++;
      candidate = [NSString stringWithFormat: @"%@ %lu", name, (unsigned long)number];
    }
  return candidate;
}

double myrintf(double a)
{
  return (floor(a + 0.5));
}


NSUInteger
FSNModifierFlagsAfterEvent(NSEvent *event, NSUInteger previous)
{
  switch ([event type])
    {
      case NSLeftMouseDown:
      case NSLeftMouseUp:
      case NSLeftMouseDragged:
      case NSRightMouseDown:
      case NSRightMouseUp:
      case NSRightMouseDragged:
      case NSOtherMouseDown:
      case NSOtherMouseUp:
      case NSOtherMouseDragged:
      case NSMouseMoved:
      case NSKeyDown:
      case NSKeyUp:
      case NSFlagsChanged:
        return [event modifierFlags] & NSDeviceIndependentModifierFlagsMask;
      default:
        return previous;
    }
}

/* The keys held now, as the last event that carried them told. */
static NSUInteger
FSNCurrentModifierFlags(void)
{
  static NSUInteger flags = 0;

  flags = FSNModifierFlagsAfterEvent([NSApp currentEvent], flags);
  return flags;
}

BOOL
FSNLinkDropCreatesAlias(void)
{
  NSUInteger flags = FSNCurrentModifierFlags();

  return (flags & NSCommandKeyMask) && (flags & NSAlternateKeyMask);
}

NSString *
FSNLinkDropOperation(void)
{
  if (FSNLinkDropCreatesAlias())
    {
      return FSNWorkspaceCreateAliasOperation;
    }
  return NSWorkspaceLinkOperation;
}

NSString *
FSNFileOperationForDrop(NSString *sourceFolder, NSString *trashPath, NSDragOperation op)
{
  if ([sourceFolder isEqual: trashPath])
    {
      return @"WorkspaceRecycleOutOperation";
    }
  switch (op)
    {
      case NSDragOperationMove:
        return NSWorkspaceMoveOperation;
      case NSDragOperationLink:
        return FSNLinkDropOperation();
      default:
        return NSWorkspaceCopyOperation;
    }
}

NSDictionary *FSNDropOperationInfo(NSString *operation, NSArray *paths,
                                   NSString *destination)
{
  NSMutableArray *files = [NSMutableArray arrayWithCapacity: [paths count]];
  NSString *source = [[paths objectAtIndex: 0] stringByDeletingLastPathComponent];
  NSString *path;
  NSEnumerator *e = [paths objectEnumerator];

  while ((path = [e nextObject]) != nil)
    {
      [files addObject: [path lastPathComponent]];
    }
  return [NSDictionary dictionaryWithObjectsAndKeys: operation, @"operation",
                       source, @"source", destination, @"destination",
                       files, @"files", nil];
}

BOOL FSNConcludeRemoteDrop(id app, NSPasteboard *pb, NSString *destination)
{
  NSData *data;

  if ([[pb types] containsObject: @"GWRemoteFilenamesPboardType"] == NO)
    {
      return NO;
    }
  data = [pb dataForType: @"GWRemoteFilenamesPboardType"];
  [app concludeRemoteFilesDragOperation: data atLocalPath: destination];
  return YES;
}

NSArray *FSNDraggedPaths(NSPasteboard *pb, BOOL acceptRemote)
{
  NSArray *types = [pb types];
  NSData *data;

  if ([types containsObject: NSFilenamesPboardType])
    {
      return [pb propertyListForType: NSFilenamesPboardType];
    }
  if (acceptRemote == NO || [types containsObject: @"GWRemoteFilenamesPboardType"] == NO)
    {
      return nil;
    }
  data = [pb dataForType: @"GWRemoteFilenamesPboardType"];
  return [[NSUnarchiver unarchiveObjectWithData: data] objectForKey: @"paths"];
}

void FSNPerformDrop(id app, NSPasteboard *pb, NSString *destination, NSDragOperation op)
{
  NSArray *paths;
  NSString *source;
  NSString *operation;

  if (FSNConcludeRemoteDrop(app, pb, destination))
    {
      return;
    }
  paths = [pb propertyListForType: NSFilenamesPboardType];
  if ([paths count] == 0)
    {
      return;
    }
  source = [[paths objectAtIndex: 0] stringByDeletingLastPathComponent];
  operation = FSNFileOperationForDrop(source, [app trashPath], op);
  [app performFileOperation: FSNDropOperationInfo(operation, paths, destination)];
}

NSDragOperation dragOperationForCurrentModifierFlags(void)
{
  return FSNDragOperationForModifierFlags(FSNCurrentModifierFlags());
}

NSDragOperation FSNDragOperationForModifierFlags(NSUInteger flags)
{
  /* Command+Alternate → Alias drop; the destination still negotiates
   * NSDragOperationLink, FSNLinkDropOperation() tells the two apart. */
  if ((flags & NSCommandKeyMask) && (flags & NSAlternateKeyMask))
    {
      return NSDragOperationLink;
    }
  /* Option → Copy */
  if (flags & NSAlternateKeyMask)
    {
      return NSDragOperationCopy;
    }
  /* Command → Link */
  if (flags & NSCommandKeyMask)
    {
      return NSDragOperationLink;
    }

  /* No relevant modifier → let caller apply volume-based default */
  return NSDragOperationMove;
}

BOOL FSNDropMustCopy(NSString *fromPath, NSString *toPath)
{
  return ([[NSFileManager defaultManager] isWritableFileAtPath: fromPath] == NO
          || pathsAreOnSameVolume(fromPath, toPath) == NO);
}

BOOL FSNPathsCanGoIntoFolder(NSArray *paths, NSString *folderPath)
{
  NSString *path = folderPath;

  if ([paths count] == 0
      || [[[paths objectAtIndex: 0] stringByDeletingLastPathComponent] isEqual: folderPath])
    {
      return NO;
    }
  while (YES)
    {
      if ([paths containsObject: path])
        {
          return NO;
        }
      if ([path isEqual: path_separator()])
        {
          return YES;
        }
      path = [path stringByDeletingLastPathComponent];
    }
}

BOOL FSNDropClashesWithSubfolder(FSNode *folder, NSArray *paths)
{
  NSString *fromPath = [[paths objectAtIndex: 0] stringByDeletingLastPathComponent];
  NSArray *names;
  NSEnumerator *e;
  FSNode *sub;

  if ([folder isDirectory] == NO || [folder isParentOfPath: fromPath] == NO)
    {
      return NO;
    }
  names = [paths valueForKey: @"lastPathComponent"];
  e = [[folder subNodes] objectEnumerator];
  while ((sub = [e nextObject]) != nil)
    {
      if ([sub isDirectory] && [names containsObject: [sub lastPathComponent]])
        {
          return YES;
        }
    }
  return NO;
}

BOOL FSNPathsCanDropIntoFolder(NSArray *paths, FSNode *folder)
{
  return (FSNPathsCanGoIntoFolder(paths, [folder path])
          && FSNDropClashesWithSubfolder(folder, paths) == NO);
}

NSDragOperation FSNDropOperationForKeys(NSDragOperation keysAsk, BOOL mustCopy)
{
  if (keysAsk & NSDragOperationMove)
    {
      return mustCopy ? NSDragOperationCopy : NSDragOperationMove;
    }
  if (keysAsk & NSDragOperationCopy)
    {
      return NSDragOperationCopy;
    }
  return NSDragOperationLink;
}

void FSNPostVolumeChange(NSString *notification, NSString *operation, NSString *path,
                         BOOL marksUnmounted)
{
  NSString *parent = [path stringByDeletingLastPathComponent];
  NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObjectsAndKeys:
    operation, @"operation",
    parent, @"source",
    parent, @"destination",
    [NSArray arrayWithObject: [path lastPathComponent]], @"files",
    nil];

  if (marksUnmounted)
    {
      [info setObject: path forKey: @"unmounted"];
    }
  [[NSNotificationCenter defaultCenter] postNotificationName: notification object: info];
}

NSDragOperation FSNFolderDropOperation(NSArray *paths, FSNode *folder, BOOL *mustCopy)
{
  if ([paths count] == 0 || FSNPathsCanDropIntoFolder(paths, folder) == NO)
    {
      return NSDragOperationNone;
    }
  *mustCopy = FSNDropMustCopy([[paths objectAtIndex: 0] stringByDeletingLastPathComponent],
                              [folder path]);
  return FSNDropOperationForKeys(dragOperationForCurrentModifierFlags(), *mustCopy);
}

NSString *FSNNameForCopyOfName(NSString *name, NSString *dir, NSBundle *strings)
{
  NSFileManager *mgr = [NSFileManager defaultManager];
  NSString *ext = [name pathExtension];
  NSString *base = [name stringByDeletingPathExtension];
  NSString *first = [strings localizedStringForKey: @"%@ copy" value: @"" table: nil];
  NSString *numbered = [strings localizedStringForKey: @"%@ copy %lu" value: @"" table: nil];
  NSString *candidate;
  NSUInteger count = 1;

  /* ".profile" is all name: its "extension" would leave nothing before it. */
  if ([base length] == 0)
    {
      base = name;
      ext = @"";
    }
  while (1)
    {
      candidate = (count == 1)
        ? [NSString stringWithFormat: first, base]
        : [NSString stringWithFormat: numbered, base, (unsigned long)count];
      if ([ext length])
        {
          candidate = [candidate stringByAppendingPathExtension: ext];
        }
      if ([mgr fileExistsAtPath: [dir stringByAppendingPathComponent: candidate]] == NO)
        {
          return candidate;
        }
      count++;
    }
}

NSImage *
FSNLinkBadgedImage(NSImage *image)
{
  return [FSNAliasIcon badgedImage: image];
}

NSImage *
FSNGitBadgedImage(NSImage *image, NSImage *logo)
{
  if (image == nil)
    {
      return nil;
    }

  NSSize sz = [image size];

  /* Read the base icon as a bitmap.  imageRepWithData: returns a rep whose
   * bitmapData is read-only (it is backed by the TIFF buffer), so we must
   * NOT write into it.  We copy the pixels into a bitmap WE allocate
   * (writable) and apply the darkening while copying. */
  NSBitmapImageRep *srcRep =
    [NSBitmapImageRep imageRepWithData: [image TIFFRepresentation]];
  if (srcRep == nil || [srcRep samplesPerPixel] < 3 || [srcRep isPlanar])
    {
      return [[image copy] autorelease];
    }

  /* No logo: nothing to overlay, return the original icon cheaply. */
  if (logo == nil)
    {
      return [[image copy] autorelease];
    }

  NSInteger w = [srcRep pixelsWide];
  NSInteger h = [srcRep pixelsHigh];

  /* Half the icon, aspect-preserving.  Anchored toward the bottom via the
   * golden ratio (badge centre at (1 - 1/phi) of the height from the bottom),
   * then lifted a further 2% of the icon height so it sits centred on the
   * front of the folder instead of poking into the tab. */
  const CGFloat golden = 0.6180339887498949;
  const CGFloat upShift = 0.02;   /* fraction of icon height to lift */
  const CGFloat strength = 0.35;  /* subtle darkening where the logo is dark;
                                   * white/transparent logo areas are left
                                   * untouched (no hue shift). */
  CGFloat badge = 0.5 * MIN (sz.width, sz.height);
  NSSize ls = [logo size];
  CGFloat scale = (ls.width > 0 && ls.height > 0)
                    ? MIN (badge / ls.width, badge / ls.height)
                    : 1.0;
  CGFloat dw = ls.width * scale;
  CGFloat dh = ls.height * scale;
  CGFloat cx = sz.width / 2.0;
  CGFloat cyFromBottom = sz.height * (1.0 - golden) + sz.height * upShift;
  NSRect dest = NSMakeRect (cx - dw / 2.0, cyFromBottom - dh / 2.0, dw, dh);

      /* Cache the logo's bitmap rep; the NSImage (from the extension) is reused
       * for every git folder, so decode it only when it changes.  Both the
       * cached rep and the logo must be RETAINED: they come from autoreleased
       * calls, and a static must not hold a dangling pointer after the current
       * autorelease pool drains (that dangling pointer was causing a crash on
       * the second selection of a git folder). */
      static NSBitmapImageRep *cachedLogoRep = nil;
      static NSImage *cachedLogoImg = nil;
      if (logo != cachedLogoImg)
        {
          [cachedLogoRep release];
          cachedLogoRep =
            [[NSBitmapImageRep imageRepWithData: [logo TIFFRepresentation]] retain];
          [cachedLogoImg release];
          cachedLogoImg = [logo retain];
        }
  NSBitmapImageRep *logoRep = cachedLogoRep;

  if (logoRep == nil || [logoRep isPlanar] || [logoRep samplesPerPixel] < 1)
    {
      return [[image copy] autorelease];
    }

  /* Build a writable RGBA bitmap and copy the base icon into it, darkening
   * only where the logo's own pixels are dark. */
  NSBitmapImageRep *dstRep = FSNRGBABitmap(w, h, YES);

  unsigned char *sdata = [srcRep bitmapData];
  NSInteger sRow = [srcRep bytesPerRow];
  NSInteger sSpp = [srcRep samplesPerPixel];
  unsigned char *ddata = [dstRep bitmapData];
  NSInteger dRow = [dstRep bytesPerRow];

  NSInteger lw = [logoRep pixelsWide];
  NSInteger lh = [logoRep pixelsHigh];
  NSInteger lSpp = [logoRep samplesPerPixel];
  NSInteger lRowBytes = [logoRep bytesPerRow];
  unsigned char *ldata = [logoRep bitmapData];

  NSInteger x0 = (NSInteger) floor (dest.origin.x);
  NSInteger x1 = (NSInteger) ceil (dest.origin.x + dw);
  /* y-up, like dest; compared against yUp below, not the top-down row. */
  NSInteger y0 = (NSInteger) floor (dest.origin.y);
  NSInteger y1 = (NSInteger) ceil (dest.origin.y + dh);
  x0 = MAX (0, x0); x1 = MIN (w, x1);
  y0 = MAX (0, y0); y1 = MIN (h, y1);

  NSInteger x;
  for (x = 0; x < w; x++)
    {
      NSInteger y;
      for (y = 0; y < h; y++)
        {
          /* src and dst are both top-down (row 0 = top).  The badge geometry
           * is expressed y-up (0 = bottom), so convert for the logo lookup. */
          unsigned char *sp = sdata + y * sRow + x * sSpp;
          unsigned char *dp = ddata + y * dRow + x * 4;
          unsigned char sa = (sSpp >= 4) ? sp[3] : 255;
          CGFloat sr = sp[0];
          CGFloat sg = sp[1];
          CGFloat sb = sp[2];

          NSInteger yUp = h - 1 - y;
          if (x >= x0 && x < x1 && yUp >= y0 && yUp < y1)
            {
              CGFloat fx = (CGFloat) (x - dest.origin.x) / dw;
              CGFloat fyUp = (CGFloat) (yUp - dest.origin.y) / dh;
              NSInteger lx = (NSInteger) (fx * (lw - 1));
              NSInteger lv = (NSInteger) ((1.0 - fyUp) * (lh - 1));
              lx = MAX (0, MIN (lx, lw - 1));
              lv = MAX (0, MIN (lv, lh - 1));

              unsigned char *lp = ldata + lv * lRowBytes + lx * lSpp;
              unsigned char la = (lSpp >= 4) ? lp[3] : 255;
              CGFloat lr, lg, lb;
              if (lSpp >= 3)
                {
                  lr = lp[0]; lg = lp[1]; lb = lp[2];
                }
              else if (lSpp == 2)
                {
                  lr = lg = lb = lp[0]; la = lp[1];
                }
              else
                {
                  lr = lg = lb = lp[0];
                }
              CGFloat lum = (0.299 * lr + 0.587 * lg + 0.114 * lb) / 255.0;
              CGFloat alpha = la / 255.0;

              /* Only the logo's own dark, opaque pixels darken the icon. */
              CGFloat dark = (1.0 - lum) * alpha * strength;
              if (dark > 0.0)
                {
                  sr *= (1.0 - dark);
                  sg *= (1.0 - dark);
                  sb *= (1.0 - dark);
                }
            }

          dp[0] = (unsigned char) sr;
          dp[1] = (unsigned char) sg;
          dp[2] = (unsigned char) sb;
          dp[3] = sa;
        }
    }

  NSImage *result = [[NSImage alloc] initWithSize: sz];
  [result addRepresentation: dstRep];
  return [result autorelease];
}

NSString *FSNBadgeCountDidChangeNotification = @"FSNBadgeCountDidChangeNotification";

/* --- Text Field Editing Error Messages */

void showAlertNoPermission(Class c, NSString *name)
{
  NSBundle *bundle = [NSBundle bundleForClass: c];

  /* The name may hold a "%": it is an argument, never part of a format. */
  NSRunAlertPanel(NSLocalizedStringFromTableInBundle(@"Error", nil, bundle, @""),
                  @"%@ \"%@\"!",
                  NSLocalizedStringFromTableInBundle(@"Continue", nil, bundle, @""),
                  nil, nil,
                  NSLocalizedStringFromTableInBundle(@"You do not have write permission for",
                                                     nil, bundle, @""),
                  name);
}

BOOL FSNOpensContentsAtPath(NSString *path)
{
  NSString *type = [[[NSFileManager defaultManager] fileAttributesAtPath: path
                                                            traverseLink: YES] fileType];

  return [type isEqualToString: NSFileTypeRegular]
         || [type isEqualToString: NSFileTypeDirectory];
}

void FSNShowCannotOpenAlert(NSString *name)
{
  NSRunAlertPanel(NSLocalizedString(@"Error", @""),
                  NSLocalizedString(@"Can't open %@!", @""),
                  NSLocalizedString(@"OK", @""),
                  nil, nil, name);
}

NSRect FSNIconRectInCellFrame(NSRect cellFrame, NSSize iconSize)
{
  return NSMakeRect(cellFrame.origin.x + 2.0,
                    cellFrame.origin.y + (cellFrame.size.height - iconSize.height) / 2.0,
                    iconSize.width, iconSize.height);
}

/* Implemented by Workspace, which FSNode cannot link. */
@interface NSObject (FSNWorkspaceOpening)
+ (id)gworkspace;
- (void)openPaths:(NSArray *)paths withApplicationNode:(FSNode *)app;
@end

void FSNOpenPathsWithApplication(NSArray *paths, FSNode *app)
{
  Class wsClass = NSClassFromString(@"Workspace");
  NSUInteger i;

  /* In Workspace the drop is an open like any other and plays its
     animation from the application's icon; another application using
     FSNode has no Workspace to ask. */
  if (wsClass != Nil && [wsClass respondsToSelector: @selector(gworkspace)])
    {
      [[wsClass gworkspace] openPaths: paths withApplicationNode: app];
      return;
    }
  for (i = 0; i < [paths count]; i++)
    {
      NS_DURING
        {
          [[NSWorkspace sharedWorkspace] openFile: [paths objectAtIndex: i]
                                  withApplication: [app name]];
        }
      NS_HANDLER
        {
          FSNShowCannotOpenAlert([app name]);
        }
      NS_ENDHANDLER
    }
}

void
FSNDrawLabelDot(NSRect dotRect, NSColor *color)
{
  if (color == nil)
    return;

  /* Drop shadow */
  [[NSColor colorWithCalibratedWhite: 0.0 alpha: 0.3] set];
  [[NSBezierPath bezierPathWithOvalInRect: NSOffsetRect(dotRect, 1, -1)] fill];

  /* Filled dot */
  [color set];
  NSBezierPath *dp = [NSBezierPath bezierPathWithOvalInRect: dotRect];
  [dp fill];

  /* Hairline border */
  [[NSColor colorWithCalibratedWhite: 0.0 alpha: 0.4] set];
  [dp setLineWidth: 0.5];
  [dp stroke];
}

NSRect
FSNLabelDotRect(NSRect iconFrame, BOOL flipped)
{
  CGFloat side = MIN(NSWidth(iconFrame), NSHeight(iconFrame));
  CGFloat size = MAX(6.0, MIN(10.0, floor(side / 2)));
  CGFloat margin = (side >= 32.0) ? 2.0 : 1.0;
  CGFloat y = flipped ? (NSMaxY(iconFrame) - margin - size) : (NSMinY(iconFrame) + margin);

  return NSMakeRect(NSMaxX(iconFrame) - margin - size, y, size, size);
}

/* The dot in front of a label's name in a menu: the size of a small
 * menu icon, the dot standing clear of the shadow drawn under it.  None
 * gets an image as large with nothing in it, so all the names line up. */
static NSImage *labelDotImage(NSColor *color)
{
  NSImage *image = [[NSImage alloc] initWithSize: NSMakeSize(12, 12)];

  [image lockFocus];
  [[NSColor clearColor] set];
  NSRectFillUsingOperation (NSMakeRect(0, 0, 12, 12), NSCompositeCopy);
  FSNDrawLabelDot(NSMakeRect(1, 2, 9, 9), color);
  [image unlockFocus];
  return AUTORELEASE (image);
}

NSArray *
FSNLabelMenuItems(SEL action, id target)
{
  /* In the order of the label numbers, 0 None to 7 Gray; the strings
   * table says Gray for the key Grey. */
  static NSString *const names[] = {
    @"None", @"Red", @"Orange", @"Yellow", @"Green", @"Blue", @"Purple", @"Grey"
  };
  NSMutableArray *items = [NSMutableArray arrayWithCapacity: 8];
  NSInteger label;

  for (label = 0; label < 8; label++)
    {
      NSColor *color = [GSFileMetadata colorForLabel: (GSFileLabel)label];
      NSMenuItem *item = [[NSMenuItem alloc]
                           initWithTitle: [[NSBundle mainBundle]
                                            localizedStringForKey: names[label]
                                                            value: names[label]
                                                            table: nil]
                                  action: action
                           keyEquivalent: @""];

      [item setTarget: target];
      [item setTag: label];
      [item setImage: labelDotImage (color)];
      [items addObject: item];
      RELEASE (item);
    }
  return items;
}

NSString *GSDirectoryDescriptionForPath(NSString *path);
static NSString *GSDirectoryDescriptionExactMatch(NSDictionary *cached,
                                                  NSString *path);
/* The wildcard keys of the table, longest first, so the first one that
 * matches is also the most specific.  Kept apart from the table because a
 * folder asks for a description once per entry, and picking the wildcard
 * keys out of all 467 keys every time was the largest single cost of
 * opening a folder. */
static NSArray *directoryDescriptionGlobKeys = nil;
static BOOL GSDirectoryGlobMatch(NSString *pattern, NSString *string);

static BOOL isSymbolicLink(NSString *path)
{
#ifdef _WIN32
  return [[[[NSFileManager defaultManager] attributesOfItemAtPath: path error: NULL] fileType]
           isEqualToString: NSFileTypeSymbolicLink];
#else
  struct stat st;

  return lstat(GW_FSREP(path), &st) == 0 && S_ISLNK(st.st_mode);
#endif
}

/* The path with every link in it followed.  The entries of a folder are
 * asked for one after another, and resolving each from the root took a
 * system call per folder above it, per entry: the folder is resolved once,
 * and only an entry that is a link itself is followed on its own.  The
 * folder is resolved again after a second, in case a link above it was
 * changed. */
static NSString *resolvedPathForDescription(NSString *path)
{
  static NSString *lastParent = nil;
  static NSString *lastResolvedParent = nil;
  static NSTimeInterval lastResolved = 0.0;
  NSString *parent = [path stringByDeletingLastPathComponent];
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  NSString *resolvedParent;

  if (isSymbolicLink(path) || [parent isEqualToString: path])
    {
      return [path stringByResolvingSymlinksInPath];
    }
  @synchronized ([FSNodeRep class])
    {
      if ([parent isEqualToString: lastParent] == NO || now - lastResolved > 1.0)
        {
          ASSIGN (lastParent, parent);
          ASSIGN (lastResolvedParent, [parent stringByResolvingSymlinksInPath]);
          lastResolved = now;
        }
      resolvedParent = AUTORELEASE (RETAIN (lastResolvedParent));
    }
  return [resolvedParent stringByAppendingPathComponent: [path lastPathComponent]];
}

NSString *
GSDirectoryDescriptionForPath(NSString *path)
{
  if ([path length] == 0)
    return nil;

  static NSDictionary *cached = nil;
  static BOOL cacheBuilt = NO;

  if (cacheBuilt == NO)
    {
      /* Build the description table once.  The first caller initializes it;
       * there is no libdispatch dependency (dispatch_once) here. */
      cacheBuilt = YES;
      NSBundle *bundle = [NSBundle bundleForClass: [FSNodeRep class]];
      NSString *plistPath = [bundle pathForResource: @"WellKnownLocations"
                                            ofType: @"plist"];
      NSDictionary *raw = [NSDictionary dictionaryWithContentsOfFile: plistPath];
      if (raw == nil)
        {
          cached = nil;
        }
      else
        {
          NSMutableDictionary *expanded = [NSMutableDictionary dictionary];
          NSString *home = NSHomeDirectory();
          NSDictionary *domains = @{
            @"$System":  @"/System",
            @"$Local":   @"/Local",
            @"$Network": @"/Network",
            @"$User":    home
          };

          for (NSString *key in raw)
            {
              NSString *desc = [raw objectForKey: key];
              NSString *resolved = key;
              for (NSString *var in domains)
                {
                  if ([resolved hasPrefix: var])
                    {
                      NSString *suffix = [resolved substringFromIndex: [var length]];
                      resolved = [[domains objectForKey: var] stringByAppendingString: suffix];
                      break;
                    }
                }
              [expanded setObject: desc forKey: resolved];
            }

          cached = [expanded copy];
          directoryDescriptionGlobKeys = [[[expanded allKeys]
            filteredArrayUsingPredicate:
              [NSPredicate predicateWithFormat: @"SELF CONTAINS '*'"]]
            sortedArrayUsingComparator: ^NSComparisonResult(id a, id b) {
              NSUInteger la = [(NSString *)a length];
              NSUInteger lb = [(NSString *)b length];

              if (la > lb) return NSOrderedAscending;
              if (la < lb) return NSOrderedDescending;
              return NSOrderedSame;
            }];
          RETAIN (directoryDescriptionGlobKeys);
        }
    }

  /* Prefer a description for the path as given: e.g. /sys/class/net/wlan0 is
   * a symlink into /sys/devices/..., but the class-specific description is
   * far more useful than the generic device-tree one.  Only when the given
   * path has no entry do we follow symlinks and use the target's description
   * (which handles real symlinks such as /var/run -> /run). */
  NSString *direct = GSDirectoryDescriptionExactMatch(cached, path);
  if (direct)
    return direct;

  NSString *resolved = resolvedPathForDescription(path);
  if (resolved && [resolved isEqualToString: path] == NO)
    {
      NSString *targetDesc = GSDirectoryDescriptionExactMatch(cached, resolved);
      if (targetDesc)
        return targetDesc;
    }

  return nil;
}

/* Exact match plus wildcard fallback: keys may contain '*' which matches
 * any run of characters (e.g. "/dev/tty*" matches "/dev/tty0", and
 * "/dev/nvme*n*p*" matches "/dev/nvme0n1p1").  When several wildcards
 * match, the longest (most specific) key wins. */
static NSString *GSDirectoryDescriptionExactMatch(NSDictionary *cached,
                                                  NSString *path)
{
  NSString *exact = [cached objectForKey: path];
  if (exact)
    return exact;

  NSUInteger i;

  for (i = 0; i < [directoryDescriptionGlobKeys count]; i++)
    {
      NSString *key = [directoryDescriptionGlobKeys objectAtIndex: i];

      if (GSDirectoryGlobMatch(key, path))
        return [cached objectForKey: key];
    }

  return nil;
}

/* Classic '*' glob match (only '*' is special; '.' and '/' are literal). */
static BOOL GSDirectoryGlobMatch(NSString *pattern, NSString *string)
{
  NSUInteger p = 0, s = 0;
  NSUInteger starP = NSNotFound, starS = 0;
  NSUInteger plen = [pattern length], slen = [string length];

  while (s < slen)
    {
      unichar pc = (p < plen) ? [pattern characterAtIndex: p] : 0;
      unichar sc = [string characterAtIndex: s];

      if (pc == '*')
        {
          starP = p;
          starS = s;
          p++;
        }
      else if (pc == sc)
        {
          p++;
          s++;
        }
      else if (starP != NSNotFound)
        {
          p = starP + 1;
          s = ++starS;
        }
      else
        {
          return NO;
        }
    }

  while (p < plen && [pattern characterAtIndex: p] == '*')
    p++;

  return (p == plen);
}

/* The alpha, in 256ths, up to which the X backend leaves a pixel out of a
 * window's shape (ALPHA_THRESHOLD in libs-back's XGServerWindow.m). */
static const CGFloat FSNShapeAlphaThreshold = 158;

NSImage *FSNShapeableImage(NSImage *picture, CGFloat scale)
{
  NSSize size = [picture size];
  NSBitmapImageRep *drawn;
  NSBitmapImageRep *bitmap;
  NSImage *image;
  NSInteger w, h, x, y;

  /* The window server can only read transparency from a bitmap: from a
   * cached picture it got none, and the window stayed a rectangle showing
   * whatever had been on the screen beneath it. */
  [picture lockFocus];
  drawn = AUTORELEASE ([[NSBitmapImageRep alloc] initWithFocusedViewRect:
    NSMakeRect(0, 0, size.width, size.height)]);
  [picture unlockFocus];

  /* At the window's size in pixels: a bitmap of the size in points, drawn
   * scaled up, was cut by a shape that no longer fitted it.  Pixels only
   * partly covered - the soft edge of an icon or a letter - have nothing
   * beneath them to blend with and showed leftovers of the screen, so each
   * is made shown or not, cut where the window server cuts the shape. */
  w = MAX (1, (NSInteger)lrint(size.width * scale));
  h = MAX (1, (NSInteger)lrint(size.height * scale));
  bitmap = FSNRGBABitmap(w, h, YES);

  for (y = 0; y < h; y++)
    {
      for (x = 0; x < w; x++)
        {
          NSInteger sx = MIN ((NSInteger)(x * [drawn pixelsWide] / w),
                              [drawn pixelsWide] - 1);
          NSInteger sy = MIN ((NSInteger)(y * [drawn pixelsHigh] / h),
                              [drawn pixelsHigh] - 1);
          NSColor *c = [[drawn colorAtX: sx y: sy]
                         colorUsingColorSpaceName: NSDeviceRGBColorSpace];
          CGFloat a = [c alphaComponent];

          if (a * 256 <= FSNShapeAlphaThreshold)
            c = [NSColor colorWithDeviceRed: 0 green: 0 blue: 0 alpha: 0];
          else if (a < 1.0)
            c = [[NSColor whiteColor] blendedColorWithFraction: a
                                                       ofColor: [c colorWithAlphaComponent: 1.0]];

          [bitmap setColor: c atX: x y: y];
        }
    }

  /* Its size in points, so that it covers its window exactly. */
  [bitmap setSize: size];
  image = AUTORELEASE ([[NSImage alloc] initWithSize: size]);
  [image setBackgroundColor: [NSColor clearColor]];
  [image addRepresentation: bitmap];

  return image;
}

NSImage *FSNDeviceImage(NSSize size, CGFloat scale, void (*draw)(void *info), void *info)
{
  NSInteger w = MAX (1, (NSInteger)lrint(size.width * scale));
  NSInteger h = MAX (1, (NSInteger)lrint(size.height * scale));
  NSImage *canvas;
  NSImage *image;
  NSBitmapImageRep *bitmap;
  NSAffineTransform *zoom = [NSAffineTransform transform];

  /* An image locked for focus has one pixel per point here, so a canvas
   * as many points big as the window has pixels gets the window's pixel
   * density; drawing into a bitmap graphics context drew nothing. */
  canvas = AUTORELEASE ([[NSImage alloc] initWithSize: NSMakeSize(w, h)]);
  [canvas setBackgroundColor: [NSColor clearColor]];
  [canvas lockFocus];
  [NSGraphicsContext saveGraphicsState];
  [zoom scaleXBy: w / size.width yBy: h / size.height];
  [zoom concat];
  draw(info);
  [NSGraphicsContext restoreGraphicsState];
  bitmap = AUTORELEASE ([[NSBitmapImageRep alloc] initWithFocusedViewRect:
    NSMakeRect(0, 0, w, h)]);
  [canvas unlockFocus];

  /* Its size in points, so that it covers its window exactly. */
  [bitmap setSize: size];
  image = AUTORELEASE ([[NSImage alloc] initWithSize: size]);
  [image setBackgroundColor: [NSColor clearColor]];
  [image addRepresentation: bitmap];

  return image;
}

void FSNReleaseFreedHeapMemory(void)
{
#ifdef __GLIBC__
  /* glibc gives memory back only from the top of the heap.  After a burst
     of short-lived allocations the freed pages below a surviving object
     stay resident for the life of the process (about 25 MB in Workspace
     after launch).  The allocators of the BSDs return such pages on their
     own, so there is nothing to do there. */
  malloc_trim(0);
#endif
}

void FSNPutBackDequeuedEvent(NSWindow *window, NSEvent *event)
{
  /* At the end of the queue the event would come after everything a busy
   * app already has waiting behind it.  For a mouse-up that is fatal to a
   * double click: the second press is handled first, the window gives the
   * first release to the view in its place (NSWindow keeps only the view of
   * the last press), and the second release, the one that opens the item,
   * reaches no view. */
  [window postEvent: event atStart: YES];
}

NSEvent *FSNNextMouseUpOrDraggedEvent(NSWindow *window)
{
  NSEvent *event = [window nextEventMatchingMask:
			     NSLeftMouseUpMask | NSLeftMouseDraggedMask];

  if ([event type] == NSLeftMouseUp)
    {
      FSNPutBackDequeuedEvent(window, event);
    }
  return event;
}

NSString *
FSNFinderDateDescription(NSDate *date, NSDate *now, BOOL relative, NSDictionary *table)
{
  NSTimeZone *zone = [NSTimeZone localTimeZone];
  NSCalendarDate *day = [date dateWithCalendarFormat: nil timeZone: zone];
  NSBundle *bundle = [NSBundle bundleForClass: [FSNode class]];
  /* The wording, the order and the clock of a date are the language's, so
   * they come from the strings table and not from code. */
  NSString *(^word)(NSString *) = ^(NSString *key) {
    NSString *found = [table objectForKey: key];
    return found ? found : NSLocalizedStringFromTableInBundle (key, nil, bundle, @"");
  };
  NSString *time = [day descriptionWithCalendarFormat: word (@"Time format")];

  if (relative)
    {
      NSCalendarDate *today = [now dateWithCalendarFormat: nil timeZone: zone];
      NSInteger difference = [today dayOfCommonEra] - [day dayOfCommonEra];
      NSString *name = nil;

      if (difference == 0)
        {
          name = word (@"Today");
        }
      else if (difference == 1)
        {
          name = word (@"Yesterday");
        }

      if (name)
        {
          return [NSString stringWithFormat: word (@"%@ at %@"), name, time];
        }
    }

  return [NSString stringWithFormat: @"%@ %@",
                   [day descriptionWithCalendarFormat: word (@"Date format")], time];
}

void FSNPopUpContextMenuForControlClick(NSView *view, NSEvent *click)
{
  NSEvent *menuEvent = [NSEvent mouseEventWithType: NSRightMouseDown
                                          location: [click locationInWindow]
                                     modifierFlags: [click modifierFlags]
                                         timestamp: [click timestamp]
                                      windowNumber: [click windowNumber]
                                           context: [click context]
                                       eventNumber: [click eventNumber]
                                        clickCount: 1
                                          pressure: [click pressure]];
  NSMenu *menu = [view menuForEvent: menuEvent];

  if (menu != nil)
    {
      [NSMenu popUpContextMenu: menu withEvent: menuEvent forView: view];
    }
}

void FSNScrollViewByPage(NSView *view, BOOL down)
{
  NSRect visible = [view visibleRect];
  /* On screen down is toward larger y only in a flipped view. */
  CGFloat step = (down == [view isFlipped]) ? NSHeight(visible) : -NSHeight(visible);

  visible.origin.y += step;
  [view scrollRectToVisible: visible];
}

void FSNScrollViewToEdge(NSView *view, BOOL top)
{
  NSRect b = [view bounds];
  BOOL atMaxY = (top != [view isFlipped]);

  [view scrollRectToVisible: NSMakeRect(NSMinX(b), atMaxY ? NSMaxY(b) - 1 : NSMinY(b), 1, 1)];
}

unsigned FSNSelectionModifiersFromEventFlags(NSUInteger flags)
{
  unsigned modifiers = FSNSelectionModifierNone;

  if (flags & NSShiftKeyMask)
    modifiers |= FSNSelectionModifierShift;
  if (flags & NSCommandKeyMask)
    modifiers |= FSNSelectionModifierCommand;
  if (flags & NSAlternateKeyMask)
    modifiers |= FSNSelectionModifierOption;
  if (flags & NSControlKeyMask)
    modifiers |= FSNSelectionModifierControl;
  return modifiers;
}

id FSNDesktopApplication(void)
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSString *appName = [defaults stringForKey: @"DesktopApplicationName"];
  NSString *selName = [defaults stringForKey: @"DesktopApplicationSelName"];

  if (appName == nil || selName == nil)
    {
      return nil;
    }
  return [[[NSBundle mainBundle] classNamed: appName]
           performSelector: NSSelectorFromString(selName)];
}
