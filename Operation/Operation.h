/* Operation.h
 *  
 * Copyright (C) 2004-2013 Free Software Foundation, Inc.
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
#import "GWFileUndoStack.h"

@class FileOpInfo;

enum {
  MOVE,
  RENAME,
  DESTROY,
  COPY,
  CREATE
};

@interface Operation : NSObject <GWFileUndoPerformer>
{
  NSMutableArray *fileOperations;
  NSUInteger fopRef;
  
  BOOL filenamesCut;
    
  NSFileManager *fm;  
  NSNotificationCenter *nc; 
}

- (void)setFilenamesCut:(BOOL)value;

- (BOOL)filenamesWasCut;

/* Why operation may not put files from source into destination, nil
 * when it may: a folder cannot go into itself or a folder inside it, an
 * item not onto itself. */
+ (NSString *)refusalForOperation:(NSString *)operation
                           source:(NSString *)source
                      destination:(NSString *)destination
                            files:(NSArray *)files;

/* Why operation may not put items into destination, nil when it may: a
 * copy, a move or a link needs a folder (or a link to one) to go into. */
+ (NSString *)destinationRefusalForOperation:(NSString *)operation
                                 destination:(NSString *)destination;

- (void)performOperation:(NSDictionary *)opdict;

- (BOOL)isLockedAction:(int)action
                onPath:(NSString *)path;

- (BOOL)isLockedByOperation:(FileOpInfo *)opinfo
                     action:(int)action
                     onPath:(NSString *)path;
                     
- (void)endOfFileOperation:(FileOpInfo *)op;

- (NSUInteger)fileOpRef;

- (BOOL)verifyFileAtPath:(NSString *)path
            forOperation:(NSString *)operation;

- (BOOL)operationsPending;

@end

