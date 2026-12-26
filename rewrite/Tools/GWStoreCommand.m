/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWStoreCommand.h"
#import <GWCore/GWAlias.h>
#import <GWCore/GWDSStore.h>
#import <GWCore/GWFolderViewState.h>

/* The folder's own records are kept under this name in its store. */
static NSString *const Self = @".";
static NSString *const Background = @"BKGD";

static NSString *const Usage =
    @"usage: dsutil <command> [arguments]\n"
    @"       dsutil <folder>                      summary of the folder's store\n"
    @"A <store> is a .DS_Store file or the folder that holds it.\n"
    @"\n"
    @"  create <store>                            write an empty store\n"
    @"  list [store]                              the records, one a line\n"
    @"  dump [store]                              every record with its value\n"
    @"  info <store>                              size, date and counts\n"
    @"  validate <store>                          check that the file is a store\n"
    @"  files <store>                             the names that have records\n"
    @"  summary <store>                           window, view, background, positions\n"
    @"  get-pos <store> <name>                    an icon position (center, y down)\n"
    @"  set-pos <store> <name> <x> <y>\n"
    @"  get-bg <store>                            the folder's background\n"
    @"  set-bg-color <store> <r> <g> <b>          components from 0.0 to 1.0\n"
    @"  set-bg-image <store> <picture>\n"
    @"  remove-bg <store>\n"
    @"  get-view <store>                          the folder's view style\n"
    @"  set-view <store> icon|list|column|gallery|flow\n"
    @"  get-<option> <store>, set-<option> <store> <value>, options:\n"
    @"    iconsize gridspacing textsize labelpos (bottom|right) arrangement (none|grid)\n"
    @"    sortby (name|date|size|kind|label|none) showinfo preview sidebar-width\n"
    @"    toolbar sidebar pathbar statusbar relative-dates (0|1 for on and off)\n"
    @"  get-column-width <store> <column>, set-column-width <store> <column> <width>\n"
    @"  get-column-visible <store> <column>, set-column-visible <store> <column> 0|1\n"
    @"    columns: name date size kind label version comments\n"
    @"  get-comment <store> <name>, set-comment <store> <name> <text>\n"
    @"  fields <store> <name>                     the codes of a name's records\n"
    @"  get <store> <name> <code>\n"
    @"  set <store> <name> <code> <type> <value>  types: bool long shor comp dutc type\n"
    @"                                            ustr blob (blob as hex digits)\n"
    @"  remove <store> <name> <code>\n";

/* The view style codes and the words for them. */
static NSDictionary *ViewStyles(void)
{
  return @{
    @"icon" : @"icnv",
    @"list" : @"Nlsv",
    @"column" : @"clmv",
    @"gallery" : @"glyv",
    @"flow" : @"Flwv"
  };
}

/* The options a get-/set- pair reads and writes: their record, key and
 * values.  "choices" maps the words of the command line to stored values;
 * without it a value is a number, a switch when "switch" is set. */
static NSDictionary *Options(void)
{
  NSDictionary *onOff = @{@"switch" : @YES};
  NSDictionary * (^option)(NSString *, NSString *, NSString *, NSDictionary *) =
      ^(NSString *record, NSString *key, NSString *label, NSDictionary *more) {
        NSMutableDictionary *o =
            [@{ @"record" : record, @"key" : key, @"label" : label } mutableCopy];
        [o addEntriesFromDictionary:more];
        return o;
      };
  return @{
    @"iconsize" : option(
        @"icvp", @"iconSize", @"Icon size",
        @{@"min" : @16,
          @"max" : @512}),
    @"gridspacing" : option(@"icvp", @"gridSpacing", @"Grid spacing", @{}),
    @"textsize" : option(@"icvp", @"textSize", @"Text size", @{}),
    @"labelpos" : option(
        @"icvp", @"labelOnBottom", @"Label position",
        @{@"choices" : @{ @"bottom" : @YES, @"right" : @NO }}),
    @"arrangement" : option(
        @"icvp", @"arrangeBy", @"Arrangement",
        @{@"choices" : @{ @"none" : @"none", @"grid" : @"grid" }}),
    @"sortby" : option(
        @"icvp", @"arrangeBy", @"Sort by", @{
          @"choices" : @{
            @"name" : @"name",
            @"date" : @"dateModified",
            @"size" : @"size",
            @"kind" : @"kind",
            @"label" : @"label",
            @"none" : @"none"
          }
        }),
    @"showinfo" : option(@"icvp", @"showItemInfo", @"Show item info", onOff),
    @"preview" : option(@"icvp", @"showIconPreview", @"Show icon preview", onOff),
    @"sidebar-width" : option(@"bwsp", @"SidebarWidth", @"Sidebar width", @{}),
    @"toolbar" : option(@"bwsp", @"ShowToolbar", @"Show toolbar", onOff),
    @"sidebar" : option(@"bwsp", @"ShowSidebar", @"Show sidebar", onOff),
    @"pathbar" : option(@"bwsp", @"ShowPathbar", @"Show path bar", onOff),
    @"statusbar" : option(@"bwsp", @"ShowStatusBar", @"Show status bar", onOff),
    @"relative-dates" : option(@"lsvp", @"useRelativeDates", @"Relative dates", onOff)
  };
}

static NSDictionary *Columns(void)
{
  return @{
    @"name" : @"name",
    @"date" : @"dateModified",
    @"size" : @"size",
    @"kind" : @"kind",
    @"label" : @"label",
    @"version" : @"version",
    @"comments" : @"comments"
  };
}

static uint64_t BigEndian(NSData *data, NSUInteger length)
{
  const uint8_t *bytes = [data bytes];
  uint64_t value = 0;
  for (NSUInteger i = 0; i < length && i < [data length]; i++) {
    value = (value << 8) | bytes[i];
  }
  return value;
}

static NSData *BigEndianData(uint64_t value, NSUInteger length)
{
  NSMutableData *data = [NSMutableData dataWithLength:length];
  uint8_t *bytes = [data mutableBytes];
  for (NSUInteger i = length; i > 0; i--) {
    bytes[i - 1] = value & 0xff;
    value >>= 8;
  }
  return data;
}

static NSString *Hex(NSData *data, NSUInteger limit)
{
  NSMutableString *hex = [NSMutableString string];
  const uint8_t *bytes = [data bytes];
  for (NSUInteger i = 0; i < [data length] && i < limit; i++) {
    [hex appendFormat:@"%s%02x", i > 0 ? " " : "", bytes[i]];
  }
  if ([data length] > limit) {
    [hex appendString:@" ..."];
  }
  return hex;
}

static NSString *OneLine(id object)
{
  NSArray *words = [[object description]
      componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  return [[words filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]]
      componentsJoinedByString:@" "];
}

/* The value of a record as a person reads it. */
static NSString *Describe(GWDSRecord *record)
{
  NSString *type = record.type;
  NSData *value = record.value;
  if ([type isEqualToString:@"bool"]) {
    return BigEndian(value, 1) ? @"true" : @"false";
  }
  if ([type isEqualToString:@"long"] || [type isEqualToString:@"shor"]) {
    return [NSString stringWithFormat:@"%d", (int32_t)BigEndian(value, 4)];
  }
  if ([type isEqualToString:@"comp"] || [type isEqualToString:@"dutc"]) {
    return [NSString stringWithFormat:@"%lld", (long long)BigEndian(value, 8)];
  }
  if ([type isEqualToString:@"type"]) {
    return [NSString
        stringWithFormat:@"\"%@\"", [[NSString alloc] initWithData:value
                                                          encoding:NSASCIIStringEncoding]];
  }
  if ([type isEqualToString:@"ustr"] && [value length] >= 4) {
    NSData *text = [value subdataWithRange:NSMakeRange(4, [value length] - 4)];
    return [NSString
        stringWithFormat:@"\"%@\"", [[NSString alloc] initWithData:text
                                                          encoding:NSUTF16BigEndianStringEncoding]];
  }
  NSData *blob = [record blob];
  if (blob == nil) {
    return [NSString stringWithFormat:@"[%@]", Hex(value, 32)];
  }
  if ([record.code isEqualToString:@"Iloc"] && [blob length] >= 8) {
    return [NSString
        stringWithFormat:@"(%d, %d)", (int32_t)BigEndian(blob, 4),
                         (int32_t)BigEndian([blob subdataWithRange:NSMakeRange(4, 4)], 4)];
  }
  id plist = [NSPropertyListSerialization propertyListWithData:blob
                                                       options:0
                                                        format:NULL
                                                         error:NULL];
  if (plist != nil) {
    return OneLine(plist);
  }
  return [NSString stringWithFormat:@"%lu bytes [%@]", (unsigned long)[blob length], Hex(blob, 32)];
}

/* The value bytes of a record of type from the command line's text; nil
 * when text is no value of that type. */
static NSData *Encode(NSString *type, NSString *text)
{
  if ([type isEqualToString:@"bool"]) {
    NSDictionary *words = @{@"0" : @0, @"1" : @1, @"false" : @0, @"true" : @1};
    NSNumber *value = [words objectForKey:[text lowercaseString]];
    return value != nil ? BigEndianData([value unsignedCharValue], 1) : nil;
  }
  NSScanner *scanner = [NSScanner scannerWithString:text];
  long long number = 0;
  BOOL isNumber = [scanner scanLongLong:&number] && [scanner isAtEnd];
  if ([type isEqualToString:@"long"] || [type isEqualToString:@"shor"]) {
    return isNumber ? BigEndianData((uint32_t)number, 4) : nil;
  }
  if ([type isEqualToString:@"comp"] || [type isEqualToString:@"dutc"]) {
    return isNumber ? BigEndianData((uint64_t)number, 8) : nil;
  }
  if ([type isEqualToString:@"type"]) {
    NSData *code = [text dataUsingEncoding:NSASCIIStringEncoding];
    return [code length] == 4 ? code : nil;
  }
  NSMutableData *data = [NSMutableData data];
  if ([type isEqualToString:@"ustr"]) {
    NSData *units = [text dataUsingEncoding:NSUTF16BigEndianStringEncoding];
    [data appendData:BigEndianData([units length] / 2, 4)];
    [data appendData:units];
    return data;
  }
  if (![type isEqualToString:@"blob"] || [text length] % 2 != 0) {
    return nil;
  }
  NSMutableData *bytes = [NSMutableData data];
  for (NSUInteger i = 0; i < [text length]; i += 2) {
    unsigned int byte = 0;
    NSScanner *pair = [NSScanner scannerWithString:[text substringWithRange:NSMakeRange(i, 2)]];
    if (![pair scanHexInt:&byte] || ![pair isAtEnd]) {
      return nil;
    }
    uint8_t b = byte;
    [bytes appendBytes:&b length:1];
  }
  [data appendData:BigEndianData([bytes length], 4)];
  [data appendData:bytes];
  return data;
}

static BOOL ParseNumber(NSString *text, double *value)
{
  NSScanner *scanner = [NSScanner scannerWithString:text];
  return [scanner scanDouble:value] && [scanner isAtEnd];
}

@interface GWStoreTool : NSObject {
@public
  NSString *_cwd;
  NSMutableString *_out;
  NSMutableString *_err;
}
@end

@implementation GWStoreTool

- (NSString *)absolute:(NSString *)path
{
  NSString *full = [path isAbsolutePath] ? path : [_cwd stringByAppendingPathComponent:path];
  return [full stringByStandardizingPath];
}

/* A folder stands for the store inside it. */
- (NSString *)storePath:(NSString *)argument
{
  NSString *path = [self absolute:argument];
  BOOL folder = NO;
  if ([[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] && folder) {
    path = [path stringByAppendingPathComponent:@".DS_Store"];
  }
  return path;
}

- (int)fail:(NSString *)message
{
  [_err appendFormat:@"dsutil: %@\n", message];
  return 1;
}

/* The store to read; nil after the error is reported. */
- (GWDSStore *)readStore:(NSString *)path
{
  if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
    [self fail:[NSString stringWithFormat:@"%@: No such file", path]];
    return nil;
  }
  GWDSStore *store = [GWDSStore storeAtPath:path];
  if (store == nil) {
    [self fail:[NSString stringWithFormat:@"%@: not a valid store file", path]];
  }
  return store;
}

/* The store to change: an empty one when there is no file yet, never one
 * that cannot be read, which would be replaced. */
- (GWDSStore *)changeStore:(NSString *)path
{
  GWDSStore *store = [GWDSStore storeAtPath:path];
  if (store == nil) {
    [self fail:[NSString stringWithFormat:@"%@: not a valid store file", path]];
  }
  return store;
}

- (int)write:(GWDSStore *)store to:(NSString *)path said:(NSString *)message
{
  if (![store writeToPath:path]) {
    return [self fail:[NSString stringWithFormat:@"%@: cannot be written", path]];
  }
  [_out appendFormat:@"%@\n", message];
  return 0;
}

- (NSMutableDictionary *)record:(NSString *)code ofStore:(GWDSStore *)store
{
  NSDictionary *stored = [store plistForName:Self code:code];
  return [(stored ?: [GWFolderViewState defaultRecordForCode:code]) mutableCopy];
}

- (NSString *)backgroundOf:(GWDSStore *)store
{
  NSDictionary *icons = [store plistForName:Self code:@"icvp"];
  NSNumber *type = [icons objectForKey:@"backgroundType"];
  if (type != nil) {
    if ([type integerValue] == 1) {
      return [NSString stringWithFormat:@"color %.3f %.3f %.3f",
                                        [[icons objectForKey:@"backgroundColorRed"] doubleValue],
                                        [[icons objectForKey:@"backgroundColorGreen"] doubleValue],
                                        [[icons objectForKey:@"backgroundColorBlue"] doubleValue]];
    }
    if ([type integerValue] == 2) {
      NSData *alias = [icons objectForKey:@"backgroundImageAlias"];
      NSString *path = [[GWAlias aliasWithRecord:alias] resolvedPath];
      return [NSString stringWithFormat:@"picture %@", path ?: @"(not found)"];
    }
    return @"default";
  }
  /* The older record: a kind, then three 16-bit color components. */
  NSData *legacy = [[store recordForName:Self code:Background] blob];
  NSString *kind = [legacy length] >= 4
                       ? [[NSString alloc] initWithData:[legacy subdataWithRange:NSMakeRange(0, 4)]
                                               encoding:NSASCIIStringEncoding]
                       : nil;
  if ([kind isEqualToString:@"ClrB"] && [legacy length] >= 10) {
    double c[3];
    for (int i = 0; i < 3; i++) {
      c[i] = BigEndian([legacy subdataWithRange:NSMakeRange(4 + 2 * i, 2)], 2) / 65535.0;
    }
    return [NSString stringWithFormat:@"color %.3f %.3f %.3f", c[0], c[1], c[2]];
  }
  return [kind isEqualToString:@"PctB"] ? @"picture" : @"default";
}

- (NSString *)viewStyleOf:(GWDSStore *)store
{
  NSString *code = [store typeCodeForName:Self code:@"vstl"];
  if (code == nil) {
    return @"not set";
  }
  NSString *word = [[ViewStyles() allKeysForObject:code] firstObject];
  return [NSString stringWithFormat:@"%@ (%@)", word ?: @"unknown", code];
}

#pragma mark - Commands on the whole file

- (int)create:(NSArray *)a
{
  NSString *path = [self storePath:[a firstObject]];
  return [self write:[[GWDSStore alloc] init]
                  to:path
                said:[NSString stringWithFormat:@"Created an empty store: %@", path]];
}

- (int)list:(NSArray *)a
{
  NSString *path = [self storePath:[a firstObject] ?: @"."];
  GWDSStore *store = [self readStore:path];
  if (store == nil) {
    return 1;
  }
  [_out appendFormat:@"%lu records in %@:\n", (unsigned long)[store.records count], path];
  for (GWDSRecord *r in store.records) {
    NSString *name = [r.name stringByPaddingToLength:MAX(24, [r.name length])
                                          withString:@" "
                                     startingAtIndex:0];
    [_out appendFormat:@"  %@ %@ (%@)\n", name, r.code, r.type];
  }
  return 0;
}

- (int)dump:(NSArray *)a
{
  NSString *path = [self storePath:[a firstObject] ?: @"."];
  GWDSStore *store = [self readStore:path];
  if (store == nil) {
    return 1;
  }
  [_out appendFormat:@"%lu records in %@\n", (unsigned long)[store.records count], path];
  NSString *name = nil;
  for (GWDSRecord *r in store.records) {
    if (![r.name isEqualToString:name]) {
      name = r.name;
      [_out appendFormat:@"\n'%@'\n", name];
    }
    [_out appendFormat:@"  %@ (%@): %@\n", r.code, r.type, Describe(r)];
  }
  return 0;
}

- (int)info:(NSArray *)a
{
  NSString *path = [self storePath:[a firstObject]];
  GWDSStore *store = [self readStore:path];
  if (store == nil) {
    return 1;
  }
  NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:path
                                                                              error:NULL];
  [_out appendFormat:@"File: %@\nSize: %llu bytes\nModified: %@\nRecords: %lu\nNames: %lu\n"
                     @"Background: %@\nView style: %@\n",
                     path, [attributes fileSize], [attributes fileModificationDate],
                     (unsigned long)[store.records count], (unsigned long)[[store names] count],
                     [self backgroundOf:store], [self viewStyleOf:store]];
  return 0;
}

- (int)validate:(NSArray *)a
{
  NSString *path = [self storePath:[a firstObject]];
  NSData *data = [NSData dataWithContentsOfFile:path];
  if (data == nil) {
    return [self fail:[NSString stringWithFormat:@"%@: No such file", path]];
  }
  GWDSStore *store = [[GWDSStore alloc] initWithData:data];
  if (store == nil) {
    [_out appendFormat:@"%@: not a valid store file\n", path];
    return 1;
  }
  NSCountedSet *types = [NSCountedSet set];
  for (GWDSRecord *r in store.records) {
    [types addObject:r.type];
  }
  [_out appendFormat:@"%@: a valid store file\n  Records: %lu\n", path,
                     (unsigned long)[store.records count]];
  for (NSString *type in [[types allObjects] sortedArrayUsingSelector:@selector(compare:)]) {
    [_out appendFormat:@"  %@: %lu\n", type, (unsigned long)[types countForObject:type]];
  }
  return 0;
}

- (int)files:(NSArray *)a
{
  NSString *path = [self storePath:[a firstObject]];
  GWDSStore *store = [self readStore:path];
  if (store == nil) {
    return 1;
  }
  NSMutableArray *names = [NSMutableArray array];
  NSCountedSet *counts = [NSCountedSet set];
  for (GWDSRecord *r in store.records) {
    if (![names containsObject:r.name]) {
      [names addObject:r.name];
    }
    [counts addObject:r.name];
  }
  [_out appendFormat:@"%lu names in %@:\n", (unsigned long)[names count], path];
  for (NSString *name in names) {
    [_out appendFormat:@"  %@ (%lu records)\n", name, (unsigned long)[counts countForObject:name]];
  }
  return 0;
}

- (int)summary:(NSArray *)a
{
  NSString *path = [self storePath:[a firstObject]];
  GWDSStore *store = [self readStore:path];
  if (store == nil) {
    return 1;
  }
  NSString *bounds = [[store plistForName:Self code:@"bwsp"] objectForKey:@"WindowBounds"];
  NSNumber *size = [[store plistForName:Self code:@"icvp"] objectForKey:@"iconSize"];
  [_out appendFormat:@"Summary of %@\n  Window bounds: %@\n  View style: %@\n  Icon size: %@\n"
                     @"  Background: %@\n  Icon positions (center, y down):\n",
                     path, bounds ?: @"not set", [self viewStyleOf:store], size ?: @"not set",
                     [self backgroundOf:store]];
  NSPoint point;
  for (GWDSRecord *r in store.records) {
    if ([r.code isEqualToString:@"Iloc"] && [store getIconLocation:&point forName:r.name]) {
      [_out appendFormat:@"    %@: (%.0f, %.0f)\n", r.name, point.x, point.y];
    }
  }
  return 0;
}

#pragma mark - Positions, background, view

- (int)getPos:(NSArray *)a
{
  GWDSStore *store = [self readStore:[self storePath:a[0]]];
  NSPoint point;
  if (store == nil) {
    return 1;
  }
  if (![store getIconLocation:&point forName:a[1]]) {
    return [self fail:[NSString stringWithFormat:@"%@ has no icon position", a[1]]];
  }
  [_out appendFormat:@"Icon position of %@: (%.0f, %.0f)\n", a[1], point.x, point.y];
  return 0;
}

- (int)setPos:(NSArray *)a
{
  NSString *path = [self storePath:a[0]];
  double x, y;
  if (!ParseNumber(a[2], &x) || !ParseNumber(a[3], &y)) {
    return [self fail:@"set-pos needs whole numbers for x and y"];
  }
  GWDSStore *store = [self changeStore:path];
  if (store == nil) {
    return 1;
  }
  [store setIconLocation:NSMakePoint(round(x), round(y)) forName:a[1]];
  return [self write:store
                  to:path
                said:[NSString stringWithFormat:@"Icon position of %@: (%.0f, %.0f)", a[1],
                                                round(x), round(y)]];
}

- (int)getBg:(NSArray *)a
{
  GWDSStore *store = [self readStore:[self storePath:a[0]]];
  if (store == nil) {
    return 1;
  }
  [_out appendFormat:@"Background: %@\n", [self backgroundOf:store]];
  return 0;
}

/* The background lives in the icon view record; the older record is
 * dropped so that no reader finds two answers. */
- (int)setBackground:(NSDictionary *)values inStore:(NSString *)path
{
  GWDSStore *store = [self changeStore:path];
  if (store == nil) {
    return 1;
  }
  NSMutableDictionary *icons = [self record:@"icvp" ofStore:store];
  [icons removeObjectForKey:@"backgroundImageAlias"];
  [icons addEntriesFromDictionary:values];
  [store setPlist:icons forName:Self code:@"icvp"];
  [store removeRecordsForName:Self codes:[NSSet setWithObject:Background]];
  return [self write:store
                  to:path
                said:[NSString stringWithFormat:@"Background: %@", [self backgroundOf:store]]];
}

- (int)setBgColor:(NSArray *)a
{
  double c[3];
  for (int i = 0; i < 3; i++) {
    if (!ParseNumber(a[i + 1], &c[i]) || c[i] < 0 || c[i] > 1) {
      return [self fail:@"set-bg-color needs three components from 0.0 to 1.0"];
    }
  }
  return [self setBackground:@{
    @"backgroundType" : @1,
    @"backgroundColorRed" : @(c[0]),
    @"backgroundColorGreen" : @(c[1]),
    @"backgroundColorBlue" : @(c[2])
  }
                     inStore:[self storePath:a[0]]];
}

- (int)setBgImage:(NSArray *)a
{
  NSData *alias = [[GWAlias aliasForPath:[self absolute:a[1]]] record];
  if (alias == nil) {
    return [self fail:[NSString stringWithFormat:@"%@: No such file", [self absolute:a[1]]]];
  }
  return [self setBackground:@{ @"backgroundType" : @2, @"backgroundImageAlias" : alias }
                     inStore:[self storePath:a[0]]];
}

- (int)removeBg:(NSArray *)a
{
  return [self setBackground:@{ @"backgroundType" : @0 } inStore:[self storePath:a[0]]];
}

- (int)getView:(NSArray *)a
{
  GWDSStore *store = [self readStore:[self storePath:a[0]]];
  if (store == nil) {
    return 1;
  }
  [_out appendFormat:@"View style: %@\n", [self viewStyleOf:store]];
  return 0;
}

- (int)setView:(NSArray *)a
{
  NSString *code = [ViewStyles() objectForKey:a[1]];
  if (code == nil) {
    return [self fail:@"set-view takes icon, list, column, gallery or flow"];
  }
  NSString *path = [self storePath:a[0]];
  GWDSStore *store = [self changeStore:path];
  if (store == nil) {
    return 1;
  }
  [store setTypeCode:code forName:Self code:@"vstl"];
  return [self write:store
                  to:path
                said:[NSString stringWithFormat:@"View style: %@", [self viewStyleOf:store]]];
}

#pragma mark - Options and columns

- (NSString *)describeOption:(NSDictionary *)option value:(id)value
{
  if (value == nil) {
    return @"not set";
  }
  NSString *word = [[[option objectForKey:@"choices"] allKeysForObject:value]
                       sortedArrayUsingSelector:@selector(compare:)]
                       .firstObject;
  if (word != nil) {
    return word;
  }
  if ([option objectForKey:@"switch"] != nil) {
    return [value boolValue] ? @"1" : @"0";
  }
  return [value description];
}

- (int)option:(NSString *)name set:(BOOL)set arguments:(NSArray *)a
{
  NSDictionary *option = [Options() objectForKey:name];
  NSString *code = [option objectForKey:@"record"];
  NSString *key = [option objectForKey:@"key"];
  NSString *label = [option objectForKey:@"label"];
  NSString *path = [self storePath:a[0]];
  if (!set) {
    GWDSStore *store = [self readStore:path];
    if (store == nil) {
      return 1;
    }
    id value = [[store plistForName:Self code:code] objectForKey:key];
    [_out appendFormat:@"%@: %@\n", label, [self describeOption:option value:value]];
    return 0;
  }
  NSDictionary *choices = [option objectForKey:@"choices"];
  id value = [choices objectForKey:a[1]];
  double number = 0;
  if (choices == nil && [option objectForKey:@"switch"] != nil) {
    value = [@{ @"0" : @NO, @"1" : @YES } objectForKey:a[1]];
  }
  else if (choices == nil && ParseNumber(a[1], &number) &&
           number >= [[option objectForKey:@"min"] doubleValue] &&
           ([option objectForKey:@"max"] == nil ||
            number <= [[option objectForKey:@"max"] doubleValue])) {
    value = @(number);
  }
  if (value == nil) {
    return [self fail:[NSString stringWithFormat:@"%@ is no value for set-%@", a[1], name]];
  }
  GWDSStore *store = [self changeStore:path];
  if (store == nil) {
    return 1;
  }
  NSMutableDictionary *record = [self record:code ofStore:store];
  [record setObject:value forKey:key];
  [store setPlist:record forName:Self code:code];
  return [self
      write:store
         to:path
       said:[NSString stringWithFormat:@"%@: %@", label, [self describeOption:option value:value]]];
}

- (int)column:(NSArray *)a key:(NSString *)key set:(BOOL)set
{
  NSString *column = [Columns() objectForKey:a[1]];
  if (column == nil) {
    return [self fail:[NSString stringWithFormat:@"%@ is no column", a[1]]];
  }
  NSString *path = [self storePath:a[0]];
  GWDSStore *store = set ? [self changeStore:path] : [self readStore:path];
  if (store == nil) {
    return 1;
  }
  NSMutableDictionary *list = [self record:@"lsvp" ofStore:store];
  NSMutableDictionary *columns = [[list objectForKey:@"columns"] mutableCopy];
  NSMutableDictionary *entry = [[columns objectForKey:column] mutableCopy];
  BOOL width = [key isEqualToString:@"width"];
  if (set) {
    double number = 0;
    if (!ParseNumber(a[2], &number) || number < 0 || (!width && number > 1)) {
      return [self fail:[NSString stringWithFormat:@"%@ is no column %@", a[2], key]];
    }
    [entry setObject:width ? @(number) : @(number != 0) forKey:key];
    [columns setObject:entry forKey:column];
    [list setObject:columns forKey:@"columns"];
    [store setPlist:list forName:Self code:@"lsvp"];
  }
  id value = [entry objectForKey:key];
  NSString *text = width ? [value description] : ([value boolValue] ? @"1" : @"0");
  NSString *message = [NSString stringWithFormat:@"Column %@ %@: %@", a[1], key, text];
  if (set) {
    return [self write:store to:path said:message];
  }
  [_out appendFormat:@"%@\n", message];
  return 0;
}

- (int)getColumnWidth:(NSArray *)a
{
  return [self column:a key:@"width" set:NO];
}

- (int)setColumnWidth:(NSArray *)a
{
  return [self column:a key:@"width" set:YES];
}

- (int)getColumnVisible:(NSArray *)a
{
  return [self column:a key:@"visible" set:NO];
}

- (int)setColumnVisible:(NSArray *)a
{
  return [self column:a key:@"visible" set:YES];
}

#pragma mark - Records of a name

- (int)getComment:(NSArray *)a
{
  GWDSStore *store = [self readStore:[self storePath:a[0]]];
  if (store == nil) {
    return 1;
  }
  NSString *comment = [store stringForName:a[1] code:@"cmmt"];
  if (comment == nil) {
    return [self fail:[NSString stringWithFormat:@"%@ has no comment", a[1]]];
  }
  [_out appendFormat:@"Comment of %@: %@\n", a[1], comment];
  return 0;
}

- (int)setComment:(NSArray *)a
{
  NSString *path = [self storePath:a[0]];
  GWDSStore *store = [self changeStore:path];
  if (store == nil) {
    return 1;
  }
  [store setString:a[2] forName:a[1] code:@"cmmt"];
  return [self write:store
                  to:path
                said:[NSString stringWithFormat:@"Comment of %@: %@", a[1], a[2]]];
}

- (int)fields:(NSArray *)a
{
  GWDSStore *store = [self readStore:[self storePath:a[0]]];
  if (store == nil) {
    return 1;
  }
  [_out appendFormat:@"Records of %@:\n", a[1]];
  for (GWDSRecord *r in store.records) {
    if ([r.name isEqualToString:a[1]]) {
      [_out appendFormat:@"  %@ (%@)\n", r.code, r.type];
    }
  }
  return 0;
}

- (int)get:(NSArray *)a
{
  GWDSStore *store = [self readStore:[self storePath:a[0]]];
  if (store == nil) {
    return 1;
  }
  GWDSRecord *record = [store recordForName:a[1] code:a[2]];
  if (record == nil) {
    return [self fail:[NSString stringWithFormat:@"%@ has no %@ record", a[1], a[2]]];
  }
  [_out appendFormat:@"%@ %@ (%@): %@\n", a[1], a[2], record.type, Describe(record)];
  return 0;
}

- (int)set:(NSArray *)a
{
  NSData *value = [a[2] length] == 4 ? Encode(a[3], a[4]) : nil;
  if (value == nil) {
    return [self
        fail:[NSString stringWithFormat:@"%@ is no %@ value for the code %@", a[4], a[3], a[2]]];
  }
  NSString *path = [self storePath:a[0]];
  GWDSStore *store = [self changeStore:path];
  if (store == nil) {
    return 1;
  }
  GWDSRecord *record = [[GWDSRecord alloc] initWithName:a[1] code:a[2] type:a[3] value:value];
  [store setRecord:record];
  return [self
      write:store
         to:path
       said:[NSString stringWithFormat:@"%@ %@ (%@): %@", a[1], a[2], a[3], Describe(record)]];
}

- (int)remove:(NSArray *)a
{
  NSString *path = [self storePath:a[0]];
  GWDSStore *store = [self readStore:path];
  if (store == nil) {
    return 1;
  }
  if ([store recordForName:a[1] code:a[2]] == nil) {
    return [self fail:[NSString stringWithFormat:@"%@ has no %@ record", a[1], a[2]]];
  }
  [store removeRecordsForName:a[1] codes:[NSSet setWithObject:a[2]]];
  return [self write:store to:path said:[NSString stringWithFormat:@"Removed %@ %@", a[1], a[2]]];
}

@end

/* Each command: its method and the fewest arguments it takes. */
static NSDictionary *Commands(void)
{
  return @{
    @"create" : @[ @"create:", @1 ],
    @"list" : @[ @"list:", @0 ],
    @"dump" : @[ @"dump:", @0 ],
    @"info" : @[ @"info:", @1 ],
    @"validate" : @[ @"validate:", @1 ],
    @"files" : @[ @"files:", @1 ],
    @"summary" : @[ @"summary:", @1 ],
    @"get-pos" : @[ @"getPos:", @2 ],
    @"set-pos" : @[ @"setPos:", @4 ],
    @"get-bg" : @[ @"getBg:", @1 ],
    @"set-bg-color" : @[ @"setBgColor:", @4 ],
    @"set-bg-image" : @[ @"setBgImage:", @2 ],
    @"remove-bg" : @[ @"removeBg:", @1 ],
    @"get-view" : @[ @"getView:", @1 ],
    @"set-view" : @[ @"setView:", @2 ],
    @"get-column-width" : @[ @"getColumnWidth:", @2 ],
    @"set-column-width" : @[ @"setColumnWidth:", @3 ],
    @"get-column-visible" : @[ @"getColumnVisible:", @2 ],
    @"set-column-visible" : @[ @"setColumnVisible:", @3 ],
    @"get-comment" : @[ @"getComment:", @2 ],
    @"set-comment" : @[ @"setComment:", @3 ],
    @"fields" : @[ @"fields:", @2 ],
    @"get" : @[ @"get:", @3 ],
    @"set" : @[ @"set:", @5 ],
    @"remove" : @[ @"remove:", @3 ]
  };
}

int GWStoreCommandRun(NSArray *arguments, NSString *cwd, NSMutableString *output,
                      NSMutableString *errors)
{
  GWStoreTool *tool = [[GWStoreTool alloc] init];
  tool->_cwd = cwd;
  tool->_out = output;
  tool->_err = errors;
  /* -v asked the shipping tool for its internals; the output here is the
   * same either way. */
  NSMutableArray *a = [arguments mutableCopy];
  [a removeObjectsInArray:@[ @"-v", @"--verbose" ]];
  NSString *command = [a firstObject];
  if (command == nil || [command isEqualToString:@"-h"] || [command isEqualToString:@"--help"]) {
    [(command == nil ? errors : output) appendString:Usage];
    return command == nil ? 1 : 0;
  }
  [a removeObjectAtIndex:0];
  NSArray *entry = [Commands() objectForKey:command];
  BOOL folder = NO;
  if (entry == nil && [a count] == 0 &&
      [[NSFileManager defaultManager] fileExistsAtPath:[tool absolute:command]
                                           isDirectory:&folder] &&
      folder) {
    return [tool summary:@[ command ]];
  }
  NSString *name = [command length] > 4 ? [command substringFromIndex:4] : nil;
  BOOL get = [command hasPrefix:@"get-"];
  if (entry == nil && (get || [command hasPrefix:@"set-"]) &&
      [Options() objectForKey:name] != nil) {
    if ([a count] < (get ? 1 : 2)) {
      return [tool fail:[NSString stringWithFormat:@"%@ needs more arguments\n%@", command, Usage]];
    }
    return [tool option:name set:!get arguments:a];
  }
  if (entry == nil) {
    return [tool fail:[NSString stringWithFormat:@"unknown command %@\n%@", command, Usage]];
  }
  if ([a count] < [[entry lastObject] unsignedIntegerValue]) {
    return [tool fail:[NSString stringWithFormat:@"%@ needs more arguments\n%@", command, Usage]];
  }
  SEL selector = NSSelectorFromString([entry firstObject]);
  int (*run)(id, SEL, NSArray *) = (int (*)(id, SEL, NSArray *))[tool methodForSelector:selector];
  return run(tool, selector, a);
}
