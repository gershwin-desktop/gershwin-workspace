/* FModuleName.m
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

static NSString *nibName = @"FModuleName";

@interface FModuleName : NSObject <FinderModulesProtocol>
{  
  IBOutlet id win;
  IBOutlet id controlsBox;
  IBOutlet id popUp;
  IBOutlet id textField;
  
  NSString *searchStr;
  NSInteger how;
  /* Set by a folder window's search field; the panel's own searches keep
   * matching case as they always have. */
  NSStringCompareOptions compareOptions;
}

- (IBAction)popUpAction:(id)sender; 

@end

@implementation FModuleName

#define CONTAINS     0
#define IS           1
#define NOT_CONTAINS 2
#define STARTS       3
#define ENDS         4

- (void)dealloc
{
  RELEASE (controlsBox);
  RELEASE (searchStr);
  [super dealloc];
}

- (id)initInterface
{
  self = [super init];

  if (self)
    {
    if (FModuleLoadControls(nibName, self, &controlsBox, &win) == NO) {
      DESTROY (self);
      return self;
    }

      searchStr = nil;
    
      [textField setStringValue: @""];

      /* Internationalization */    
    FModuleSetPopUpTitles(popUp, [NSArray arrayWithObjects: @"contains", @"is", @"contains not", @"starts with", @"ends with", nil]);
    }
  
  return self;
}

- (IBAction)popUpAction:(id)sender
{
}

- (id)initWithSearchCriteria:(NSDictionary *)criteria
                  searchTool:(id)tool
{
  self = [super init];

  if (self) {
    ASSIGN (searchStr, [criteria objectForKey: @"what"]);
    how = [[criteria objectForKey: @"how"] integerValue];
    compareOptions = [[criteria objectForKey: @"caseInsensitive"] boolValue]
      ? NSCaseInsensitiveSearch : 0;
  }
  
  return self;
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
  return NSLocalizedString(@"name", @"");
}

- (NSDictionary *)searchCriteria
{
  return FModuleTextCriteria(popUp, textField);
}

- (BOOL)checkPath:(NSString *)path 
   withAttributes:(NSDictionary *)attributes
{
  CREATE_AUTORELEASE_POOL(pool);
  NSString *fname = [path lastPathComponent];
  BOOL pathok = NO;
  
  switch(how) {
    case IS:
      pathok = ([fname compare: searchStr options: compareOptions] == NSOrderedSame);
      break;
  
    case NOT_CONTAINS:
      pathok = ([fname rangeOfString: searchStr options: compareOptions].location
                == NSNotFound);
      break;

    case CONTAINS:
      pathok = ([fname rangeOfString: searchStr options: compareOptions].location
                != NSNotFound);
      break;

    case STARTS:
      pathok = ([fname rangeOfString: searchStr
                             options: compareOptions | NSAnchoredSearch].location
                != NSNotFound);
      break;

    case ENDS:
      pathok = ([fname rangeOfString: searchStr
                             options: compareOptions | NSAnchoredSearch | NSBackwardsSearch]
                  .location != NSNotFound);
      break;
  }
  
  RELEASE (pool);
  
  return pathok;
}

- (BOOL)metadataModule
{
  return NO;
}

@end
