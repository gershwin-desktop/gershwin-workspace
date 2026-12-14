/* MDKFSFilter.h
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

#ifndef MDK_FS_FILTER_H
#define MDK_FS_FILTER_H

#include <Foundation/Foundation.h>
#include "MDKQuery.h"
#include "MDKAttribute.h"
#include "FSNode.h"

@interface MDKFSFilter : NSObject 
{
  id srcvalue;
  MDKOperatorType optype;
}

+ (id)filterForAttribute:(MDKAttribute *)attr
            operatorType:(MDKOperatorType)type
             searchValue:(id)value;

- (id)initWithSearchValue:(id)value
             operatorType:(MDKOperatorType)type;

- (BOOL)filterNode:(FSNode *)node;

/* How the node's value orders against the search value; subclasses say. */
- (NSComparisonResult)compareNode:(FSNode *)node;

@end


@interface MDKFSFilterOwner : MDKFSFilter
@end

@interface MDKFSFilterOwnerId : MDKFSFilter
@end

@interface MDKFSFilterGroup : MDKFSFilter
@end

@interface MDKFSFilterGroupId : MDKFSFilter
@end

@interface MDKFSFilterSize : MDKFSFilter
@end

@interface MDKFSFilterModDate : MDKFSFilter
@end

/* Days compare as for the modification date. */
@interface MDKFSFilterCrDate : MDKFSFilterModDate
@end

#endif // MDK_FS_FILTER_H

