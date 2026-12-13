/* GMDSSQLFunctions.m - SQL functions gmds and mdextractor share, moved here
 * from gmds.m and mdextractor.m, which each had a copy.
 *  
 * Copyright (C) 2006-2013 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@dtedu.net>
 * Date: February 2006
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
#include <sys/stat.h>
#include <stdlib.h>
#include <string.h>
#include "GMDSSQLFunctions.h"

void GMDSPathExists(sqlite3_context *context, int argc, sqlite3_value **argv)
{
  const unsigned char *path = sqlite3_value_text(argv[0]);
  int exists = 0;
  
  if (path) {
    struct stat statbuf;  
    exists = (stat((const char *)path, &statbuf) == 0);
  }
     
  sqlite3_result_int(context, exists);
}

void GMDSPathMoved(sqlite3_context *context, int argc, sqlite3_value **argv)
{
  // old dirname, and its length
  const unsigned char *oldbase = sqlite3_value_text(argv[0]);
  int oldblen = strlen((const char *)oldbase);

  // new dirname, and its length
  const unsigned char *newbase = sqlite3_value_text(argv[1]);
  int newblen = strlen((const char *)newbase);

  // old full path, and its length
  const unsigned char *oldpath = sqlite3_value_text(argv[2]);
  int oldplen = strlen((const char *)oldpath);

  // new full path, and its length
  char *newpath = NULL;
  int newplen = newblen + (oldplen - oldblen);

  int i = newblen;
  int j;

  /////

  // allocate space for new path + nul terminator
  newpath = malloc(newplen + 1);

  // copy the new dirname over, but restrict up to allocated space.
  // add a null terminator in case the newbase is exactly newplen
  // in size.
  strncpy(newpath, (const char *)newbase, newplen);
  newpath[newplen] = '\0';

  // concatenate the new pathname.
  // equivalent of: strncat(newpath, oldpath+oldblen, newplen),
  // which may be safer as it will also add a nul terminator at
  // newpath[newplen].
  for (j = oldblen; j < oldplen; j++) {
    newpath[i] = oldpath[j];
    i++;
  }
  newpath[i] = '\0';

  // return the path.
  sqlite3_result_text(context, newpath, strlen(newpath), SQLITE_TRANSIENT);

  free(newpath);
}

void GMDSTimeStamp(sqlite3_context *context, int argc, sqlite3_value **argv)
{
  NSTimeInterval interval = [[NSDate date] timeIntervalSinceReferenceDate];

  sqlite3_result_double(context, interval);
}
