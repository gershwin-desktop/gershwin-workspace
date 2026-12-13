/* IconsPref.h
 *  
 * Copyright (C) 2003 Free Software Foundation, Inc.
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


#ifndef ICONS_PREF_H
#define ICONS_PREF_H

#include <Foundation/Foundation.h>
#include "PrefProtocol.h"

@class Workspace;

@interface IconsPref : NSObject <PrefProtocol>
{
  IBOutlet id win;
  IBOutlet id prefbox;
  IBOutlet id thumbbox; 
  IBOutlet id thumbCheck; 
  /* Made in code below the Thumbnails box, which the nib has alone. */
  NSBox *namesBox;
  NSButton *wrapCheck;

  Workspace *gw;  
}

- (IBAction)setUnsetThumbnails:(id)sender;

/* Names too long for one line go on two under their icons, in the icon
 * views and on the desktop. */
- (IBAction)setWrapsLabels:(id)sender;

@end

#endif // ICONS_PREF_H
