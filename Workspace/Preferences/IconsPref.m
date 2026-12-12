/* IconsPref.m
 *  
 * Copyright (C) 2003-2010 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: August 2001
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
#import <GNUstepBase/GNUstep.h>

#import "AppearanceMetrics.h"
#import "IconsPref.h"
#import "Workspace.h"
#import <FSNode/FSNodeRep.h>

static NSString *nibName = @"IconsPref";

@implementation IconsPref

- (void)dealloc
{
  RELEASE(namesBox);
  RELEASE(wrapCheck);
  RELEASE (prefbox);
  [super dealloc];
}

- (id)init
{
  self = [super init];
  
  if (self) {  
  
		if ([NSBundle loadNibNamed: nibName owner: self] == NO) {
    } else {  
      NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults]; 

      RETAIN (prefbox);
      RELEASE (win); 
     
      gw = [Workspace gworkspace];
  
      [thumbCheck setState: [defaults boolForKey: @"use_thumbnails"] ? NSOnState : NSOffState];  
      
      /* Internationalization */
      [thumbbox setTitle: NSLocalizedString(@"Thumbnails", @"")];
      [thumbCheck setTitle: NSLocalizedString(@"use thumbnails", @"")];

      [self makeNamesBox];
    }  
  }
  
  return self;
}

/* A box like the Thumbnails one, the space between buttons below it, its
 * check box where that box has its own; both boxes are widened alike when
 * the title needs it. */
- (void)makeNamesBox
{
  NSRect boxFrame = [thumbbox frame];
  NSRect checkFrame = [thumbCheck frame];
  CGFloat chrome = NSWidth(boxFrame) - NSWidth([[thumbbox contentView] frame]);
  CGFloat needed;
  id value = [[NSUserDefaults standardUserDefaults] objectForKey:FSNWrapsIconLabelsDefaultsKey];

  wrapCheck = [[NSButton alloc] initWithFrame:checkFrame];
  [wrapCheck setButtonType:NSSwitchButton];
  [wrapCheck setFont:[thumbCheck font]];
  [wrapCheck setTitle:NSLocalizedString(@"Show long names on two lines", @"")];
  [wrapCheck sizeToFit];
  checkFrame.size.width = NSWidth([wrapCheck frame]);
  [wrapCheck setFrame:checkFrame];
  [wrapCheck setState:(value == nil || [value boolValue]) ? NSOnState : NSOffState];
  [wrapCheck setTarget:self];
  [wrapCheck setAction:@selector(setWrapsLabels:)];

  needed = NSMaxX(checkFrame) + NSMinX(checkFrame) + chrome;
  if (needed > NSWidth(boxFrame)) {
    boxFrame.origin.x = floor(NSMinX(boxFrame) - (needed - NSWidth(boxFrame)) / 2);
    boxFrame.size.width = ceil(needed);
    [thumbbox setFrame:boxFrame];
  }

  boxFrame.origin.y -= NSHeight(boxFrame) + METRICS_BUTTON_VERT_INTERSPACE;
  namesBox = [[NSBox alloc] initWithFrame:boxFrame];
  [namesBox setTitle:NSLocalizedString(@"Names", @"")];
  [namesBox setTitlePosition:[thumbbox titlePosition]];
  [namesBox setBorderType:[thumbbox borderType]];
  [namesBox setTitleFont:[thumbbox titleFont]];
  [namesBox setContentViewMargins:[thumbbox contentViewMargins]];
  [namesBox setAutoresizingMask:[thumbbox autoresizingMask]];
  [[namesBox contentView] addSubview:wrapCheck];
  [prefbox addSubview:namesBox];
}

- (IBAction)setWrapsLabels:(id)sender
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

  /* Every icon view takes it up from the defaults (FSNIconsView). */
  [defaults setBool:([sender state] == NSOnState) forKey:FSNWrapsIconLabelsDefaultsKey];
  [defaults synchronize];
}

- (NSView *)prefView
{
  return prefbox;
}

- (NSString *)prefName
{
  return NSLocalizedString(@"Icons", @"");
}

- (IBAction)setUnsetThumbnails:(id)sender
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults]; 
  unsigned int state = [sender state];

  [defaults setBool: ((state == NSOnState) ? YES : NO)
             forKey: @"use_thumbnails"];
  [defaults synchronize];  
  
  [gw setUsesThumbnails: ((state == NSOnState) ? YES : NO)];
}

@end
