/* FModuleAnnotations.m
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

static NSString *nibName = @"FModuleAnnotations";

@interface FModuleAnnotations : NSObject <FinderModulesProtocol>
{  
  IBOutlet id win;
  IBOutlet id controlsBox;
  IBOutlet id popUp;
  IBOutlet id textField;

  NSString *contentsStr;
  NSInteger how;
  
  id searchtool;
}

- (IBAction)popUpAction:(id)sender; 

@end

@implementation FModuleAnnotations

#define ONE_WORD      0
#define ALL_WORDS     1
#define EXACT_PHRASE  2
#define WITHOUT_WORDS 3

- (void)dealloc
{
  RELEASE (controlsBox);
  RELEASE (contentsStr);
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

    contentsStr = nil;
    
    [textField setStringValue: @""];

    /* Internationalization */    
    FModuleSetPopUpTitles(popUp, [NSArray arrayWithObjects: @"contains one of", @"contains all of", @"with exactly", @"without one of", nil]);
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
    ASSIGN (contentsStr, [criteria objectForKey: @"what"]);
    how = [[criteria objectForKey: @"how"] integerValue];
    searchtool = tool;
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
  return NSLocalizedString(@"annotations", @"");
}

- (NSDictionary *)searchCriteria
{
  return FModuleTextCriteria(popUp, textField);
}

- (BOOL)checkPath:(NSString *)path 
   withAttributes:(NSDictionary *)attributes
{
  CREATE_AUTORELEASE_POOL(pool);
  NSString *annotations = [searchtool ddbdGetAnnotationsForPath: path];
  NSRange range;
  BOOL found = NO;
  
  if (annotations) {
    if (how == EXACT_PHRASE) {
      range = [annotations rangeOfString: contentsStr
                                 options: NSCaseInsensitiveSearch];
      found = (range.location != NSNotFound);    
    } else {
      NSArray *words = [contentsStr componentsSeparatedByString: @" "];
      NSUInteger i;

      for (i = 0; i < [words count]; i++) {
        NSString *word = [words objectAtIndex: i];

        if ([word length] && ([word isEqual: @" "] == NO)) {
          range = [annotations rangeOfString: word
                                     options: NSCaseInsensitiveSearch];
          if (how == ONE_WORD) {
            if (range.location != NSNotFound) {
              found = YES;
              break;
            }

          } else if (how == ALL_WORDS) {
            found = YES;
            if (range.location == NSNotFound) {
              found = NO;
              break;
            }

          } else if (how == WITHOUT_WORDS) {
            found = YES;
            if (range.location != NSNotFound) {
              found = NO;
              break;
            }
          }      
        }
      }    
    }
  }
  
  RELEASE (pool);
    
  return found;
}

- (BOOL)metadataModule
{
  return YES;
}

@end

