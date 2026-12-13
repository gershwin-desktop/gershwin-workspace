/* FModuleContents.m
 *  
 * Copyright (C) 2004-2016 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: March 2004
 *
 * This file is part of the GNUstep Workspace application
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

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <string.h>
#import "FinderModulesProtocol.h"

/* Files are searched this many bytes at a time, so a file of any size
 * takes the same memory. */
static const NSUInteger GWContentsReadSize = 65536;

/* How many of the first bytes of "data" are whole UTF-8 characters: a
 * read can end inside a character, whose remaining bytes come with the
 * next read. */
static NSUInteger completeUTF8Length(NSData *data)
{
  const unsigned char *b = [data bytes];
  NSUInteger n = [data length];
  NSUInteger lead = n;
  NSUInteger back;
  NSUInteger need;

  for (back = 0; back < 4 && back < n; back++) {
    if ((b[n - 1 - back] & 0xC0) != 0x80) {
      lead = n - 1 - back;
      break;
    }
  }
  if (lead == n) {
    return n;
  }
  if (b[lead] < 0x80) {
    need = 1;
  } else if ((b[lead] & 0xE0) == 0xC0) {
    need = 2;
  } else if ((b[lead] & 0xF0) == 0xE0) {
    need = 3;
  } else {
    need = 4;
  }
  return (lead + need > n) ? lead : n;
}

static NSString *nibName = @"FModuleContents";

@interface FModuleContents : NSObject <FinderModulesProtocol>
{  
  IBOutlet id win;
  IBOutlet id controlsBox;
  IBOutlet id label;
  IBOutlet id textField;
  NSInteger index;
  BOOL used;

  NSString *searchStr;
}

@end

@implementation FModuleContents

- (void)dealloc
{
  RELEASE (controlsBox);
  RELEASE (searchStr);
  [super dealloc];
}

- (id)initInterface
{
  self = [super init];

  if (self) {
		if ([NSBundle loadNibNamed: nibName owner: self] == NO) {
      DESTROY (self);
      return self;
    }

    RETAIN (controlsBox);
    RELEASE (win);

    used = NO;
    index = 0;
    
    searchStr = nil;
    
    [textField setStringValue: @""];

    /* Internationalization */    
    [label setStringValue: NSLocalizedString(@"includes", @"")];
  }
  
  return self;
}

- (id)initWithSearchCriteria:(NSDictionary *)criteria
                  searchTool:(id)tool
{
  self = [super init];

  if (self) {
    ASSIGN (searchStr, [criteria objectForKey: @"what"]);
  }
  
	return self;
}

- (void)setControlsState:(NSDictionary *)info
{
  NSString *str = [info objectForKey: @"what"];
  
  if (str && [str length]) {
    [textField setStringValue: str];
  }
}

- (id)controls
{
  return controlsBox;
}

- (NSString *)moduleName
{
  return NSLocalizedString(@"contents", @"");
}

- (BOOL)used
{
  return used;
}

- (void)setInUse:(BOOL)value
{
  used = value;
}

- (NSInteger)index
{
  return index;
}

- (void)setIndex:(NSInteger)idx
{
  index = idx;
}

- (NSDictionary *)searchCriteria
{
  NSString *str = [textField stringValue];
  
  if ([str length] != 0) {
    return [NSDictionary dictionaryWithObject: str forKey: @"what"];
  }

  return nil;
}

/* Whether the file contains the search term, compared without case like
 * any search field. The file is read GWContentsReadSize bytes at a time;
 * each read is searched together with the end of the one before it, so a
 * term across two reads is found. Text is read as UTF-8, or as Latin-1
 * where it is not UTF-8. A file with a NUL in its first 256 bytes is
 * binary and is not searched. */
- (BOOL)checkPath:(NSString *)path 
   withAttributes:(NSDictionary *)attributes
{
  NSFileHandle *handle;
  NSMutableData *pending;
  NSString *tail = @"";
  BOOL first = YES;
  BOOL contains = NO;

  if ([attributes fileType] != NSFileTypeRegular) {
    return NO;
  }
  if ([searchStr length] == 0) {
    return YES;
  }
  handle = [NSFileHandle fileHandleForReadingAtPath: path];
  if (handle == nil) {
    return NO;
  }
  pending = [NSMutableData data];
  RETAIN (tail);
  while (contains == NO) {
    CREATE_AUTORELEASE_POOL(pool);
    NSData *chunk = [handle readDataOfLength: GWContentsReadSize];
    NSUInteger complete;
    NSString *text;
    NSString *window;
    NSUInteger keep;

    if ([chunk length] == 0) {
      RELEASE (pool);
      break;
    }
    if (first) {
      NSUInteger probe = MIN([chunk length], (NSUInteger)256);

      first = NO;
      if (memchr([chunk bytes], 0, probe) != NULL) {
        RELEASE (pool);
        break;
      }
    }
    [pending appendData: chunk];
    complete = completeUTF8Length(pending);
    text = AUTORELEASE ([[NSString alloc]
      initWithData: [pending subdataWithRange: NSMakeRange(0, complete)]
          encoding: NSUTF8StringEncoding]);
    if (text == nil) {
      complete = [pending length];
      text = AUTORELEASE ([[NSString alloc] initWithData: pending
                                                encoding: NSISOLatin1StringEncoding]);
    }
    [pending replaceBytesInRange: NSMakeRange(0, complete) withBytes: NULL length: 0];

    window = [tail stringByAppendingString: text];
    contains = ([window rangeOfString: searchStr
                              options: NSCaseInsensitiveSearch].location != NSNotFound);
    /* Twice the term's length: a match without case can be longer than
     * the term itself (a capital sharp s is "SS"). */
    keep = MIN([window length], 2 * [searchStr length]);
    RELEASE (tail);
    tail = RETAIN ([window substringFromIndex: [window length] - keep]);
    RELEASE (pool);
  }
  RELEASE (tail);
  [handle closeFile];
  return contains;
}

- (BOOL)readsFileContents
{
  return YES;
}

- (NSComparisonResult)compareModule:(id <FinderModulesProtocol>)module
{
  NSInteger i1 = [self index];
  NSInteger i2 = [module index];

  if (i1 < i2) {
    return NSOrderedAscending;
  } else if (i1 > i2) {
    return NSOrderedDescending;
  } 

  return NSOrderedSame;
}

- (BOOL)reliesOnModDate
{
  return YES;
}

- (BOOL)metadataModule
{
  return NO;
}

@end

