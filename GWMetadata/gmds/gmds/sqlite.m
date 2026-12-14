/* sqlite.m
 *  
 * Copyright (C) 2006 Free Software Foundation, Inc.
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
 * Foundation, Inc., 59 Temple Place - Suite 330, Boston, MA 02111-1307, USA.
 */

#include <stdio.h>
#include <unistd.h>
#include <sys/types.h>
#include <sys/stat.h>
#include "sqlite.h"

#define MAX_RETRY 1000

sqlite3 *opendbAtPath(NSString *path)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSArray *components = [path pathComponents];
  unsigned count = [components count];
  NSString *dbname = [components objectAtIndex: count - 1];
  NSString *dbpath = [NSString string];
  sqlite3 *db = NULL;
  int dberr;
  unsigned i;

  for (i = 0; i < (count - 1); i++) {
    NSString *dir = [components objectAtIndex: i];
    BOOL isdir;    

    dbpath = [dbpath stringByAppendingPathComponent: dir];

    if (([fm fileExistsAtPath: dbpath isDirectory: &isdir] &isdir) == NO) {
      if ([fm createDirectoryAtPath: dbpath attributes: nil] == NO) { 
        return NULL;
      }
    }
  }

  dbpath = [dbpath stringByAppendingPathComponent: dbname];
  dberr = sqlite3_open([dbpath fileSystemRepresentation], &db);
    
  if (dberr != SQLITE_OK) {
		return NULL;	    
  }
      
  return db;  
}

BOOL performWriteQuery(sqlite3 *db, NSString *query)
{
  const char *qbuff = [query UTF8String];
  struct sqlite3_stmt *stmt;
  int retry = 0;
  int err;
  
  err = sqlite3_prepare(db, qbuff, strlen(qbuff), &stmt, NULL);
  
  if (err != SQLITE_OK) {
    return NO;
  }
  
  while (1) {
    err = sqlite3_step(stmt);

    if (err == SQLITE_DONE) {
      break;
      
    } else if (err == SQLITE_BUSY) {
      CREATE_AUTORELEASE_POOL(arp); 
      usleep(100000); // 0.1 seconds
      RELEASE (arp);

      if (retry++ > MAX_RETRY) {
        sqlite3_finalize(stmt);
		    return NO;
      }

    } else {
      sqlite3_finalize(stmt);
      return NO;
    }
  }

  sqlite3_finalize(stmt);
  
  return YES;
}
