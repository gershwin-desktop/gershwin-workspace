/* FModuleOwner.m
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
#import "FinderModulesProtocol.h"
#import "FModuleControls.h"

static NSString *nibName = @"FModuleOwner";

@interface FModuleOwner : NSObject <FinderModulesProtocol>
{  
  IBOutlet id win;
  IBOutlet id controlsBox;
  IBOutlet id popUp;
  IBOutlet id textField;

  NSFileManager *fm;
  NSString *owner;
  NSInteger how;
}

- (IBAction)popUpAction:(id)sender; 

@end

@implementation FModuleOwner

#define IS     0               
#define IS_NOT 1         

- (void)dealloc
{
  RELEASE (controlsBox);
  RELEASE (owner);
  [super dealloc];
}

- (id)initInterface
{
  self = [super init];

  if (self) {
    if (FModuleLoadControls(nibName, self, &controlsBox, &win) == NO) {
      DESTROY (self);
      return self;
    }

    owner = nil;
    
    [textField setStringValue: @""];

    /* Internationalization */    
    FModuleSetPopUpTitles(popUp, [NSArray arrayWithObjects: @"is", @"is not", nil]);
  }
  
  return self;
}

- (id)initWithSearchCriteria:(NSDictionary *)criteria
                  searchTool:(id)tool
{
  self = [super init];

  if (self) {
    ASSIGN (owner, [criteria objectForKey: @"what"]);
    how = [[criteria objectForKey: @"how"] intValue];
    fm = [NSFileManager defaultManager];
  }
  
  return self;
}

- (IBAction)popUpAction:(id)sender
{
}

- (void)setControlsState:(NSDictionary *)info
{
  FModuleShowTextCriteria(info, popUp, textField);
}

- (id)controls
{
  return controlsBox;
}

- (NSString *)moduleName
{
  return NSLocalizedString(@"owner", @"");
}

- (NSDictionary *)searchCriteria
{
  return FModuleTextCriteria(popUp, textField);
}

- (BOOL)checkPath:(NSString *)path 
   withAttributes:(NSDictionary *)attributes
{
  BOOL found = [owner isEqual: [attributes fileOwnerAccountName]];
  return (how == IS) ? found : !found;
}

- (BOOL)metadataModule
{
  return NO;
}

@end















