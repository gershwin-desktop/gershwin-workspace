/* MDKFSFilter.m
 *  
 * Copyright (C) 2006 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@fibernet.ro>
 * Date: December 2006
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

#include <Foundation/Foundation.h>
#include <AppKit/AppKit.h>
#include "MDKFSFilter.h"

@implementation MDKFSFilter

- (void)dealloc
{
  TEST_RELEASE (srcvalue);
  [super dealloc];
}

+ (id)filterForAttribute:(MDKAttribute *)attr
            operatorType:(MDKOperatorType)type
             searchValue:(id)value
{
  Class filterclass = NSClassFromString([attr fsFilterClassName]);
  
  if (filterclass) {
    id filter = [[filterclass alloc] initWithSearchValue: value 
                                            operatorType: type];
    return AUTORELEASE (filter);
  } else 

  return nil;
}

- (id)initWithSearchValue:(id)value
             operatorType:(MDKOperatorType)type
{
  self = [super init];
  
  if (self) {  
    ASSIGN (srcvalue, value);
    optype = type;
  }

  return self;
}

/* Filters agree on what each operator means and differ only in how a
   node's value orders against the search value. */
- (BOOL)filterNode:(FSNode *)node
{
  NSComparisonResult order = [self compareNode: node];

  switch (optype) {
    case MDKLessThanOperatorType:
      return (order == NSOrderedAscending);
    case MDKGreaterThanOperatorType:
      return (order == NSOrderedDescending);
    case MDKGreaterThanOrEqualToOperatorType:
      return (order != NSOrderedAscending);
    case MDKEqualToOperatorType:
      return (order == NSOrderedSame);
    case MDKNotEqualToOperatorType:
      return (order != NSOrderedSame);
    default:
      return NO;
  }
}

- (NSComparisonResult)compareNode:(FSNode *)node
{
  [self subclassResponsibility: _cmd];
  return NSOrderedSame;
}

@end

static NSComparisonResult
compareNumbers(double nodeValue, double searchValue)
{
  if (nodeValue < searchValue) {
    return NSOrderedAscending;
  }
  return (nodeValue > searchValue) ? NSOrderedDescending : NSOrderedSame;
}

/* Names only ever match or differ. */
static NSComparisonResult
compareNames(NSString *nodeValue, id searchValue)
{
  return [searchValue isEqual: nodeValue] ? NSOrderedSame : NSOrderedAscending;
}


@implementation MDKFSFilterOwner

- (NSComparisonResult)compareNode:(FSNode *)node
{
  return compareNames([node owner], srcvalue);
}

@end


@implementation MDKFSFilterOwnerId

- (NSComparisonResult)compareNode:(FSNode *)node
{
  return compareNumbers([[node ownerId] intValue], [srcvalue intValue]);
}

@end


@implementation MDKFSFilterGroup

- (NSComparisonResult)compareNode:(FSNode *)node
{
  return compareNames([node group], srcvalue);
}

@end


@implementation MDKFSFilterGroupId

- (NSComparisonResult)compareNode:(FSNode *)node
{
  return compareNumbers([[node groupId] intValue], [srcvalue intValue]);
}

@end


@implementation MDKFSFilterSize

/* The search value is in KiB. */
- (NSComparisonResult)compareNode:(FSNode *)node
{
  return compareNumbers([node fileSize] >> 10, [srcvalue intValue]);
}

@end


#define DAY_TI (60.0 * 60 * 24)

@implementation MDKFSFilterModDate

- (NSDate *)dateOfNode:(FSNode *)node
{
  return [node modificationDate];
}

/* The search value is a day's midnight, and the whole day is the same. */
- (NSComparisonResult)compareNode:(FSNode *)node
{
  NSTimeInterval date = [[self dateOfNode: node] timeIntervalSinceReferenceDate];
  NSTimeInterval midnight = [srcvalue doubleValue];

  if (date < midnight) {
    return NSOrderedAscending;
  }
  return (date >= midnight + DAY_TI) ? NSOrderedDescending : NSOrderedSame;
}

@end


@implementation MDKFSFilterCrDate

- (NSDate *)dateOfNode:(FSNode *)node
{
  return [node creationDate];
}

@end
