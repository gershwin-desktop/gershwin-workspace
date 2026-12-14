/* SQLite.m
 *  
 * Copyright (C) 2006-2013 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: May 2006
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

#include <stdio.h>
#include <unistd.h>
#include <sys/types.h>
#include <sys/stat.h>
#include <limits.h>
#include <float.h>
#include "config.h"

#import "SQLite.h"



#define MAX_RETRY 1000

int SQLiteStepWaitingIfBusy(sqlite3_stmt *stmt)
{
  int retry = 0;
  int err;

  while ((err = sqlite3_step(stmt)) == SQLITE_BUSY && retry++ < MAX_RETRY) {
    usleep(100000);
  }
  return err;
}

id SQLiteColumnValue(sqlite3_stmt *stmt, int column)
{
  switch (sqlite3_column_type(stmt, column)) {
    case SQLITE_INTEGER:
      return [NSNumber numberWithInt: sqlite3_column_int(stmt, column)];
    case SQLITE_FLOAT:
      return [NSNumber numberWithDouble: sqlite3_column_double(stmt, column)];
    case SQLITE_TEXT:
      return [NSString stringWithUTF8String: (const char *)sqlite3_column_text(stmt, column)];
    case SQLITE_BLOB:
      return [NSData dataWithBytes: sqlite3_column_blob(stmt, column)
                            length: sqlite3_column_bytes(stmt, column)];
    default:
      return nil;
  }
}

/* Reads every row a statement yields, each as a dictionary keyed by column
 * name, stopping at the end or at the first error. */
static NSArray *rowsOfStatement(sqlite3_stmt *stmt)
{
  NSMutableArray *rows = [NSMutableArray array];

  while (SQLiteStepWaitingIfBusy(stmt) == SQLITE_ROW) {
    NSMutableDictionary *row = [NSMutableDictionary dictionary];
    int count = sqlite3_data_count(stmt);
    int i;

    /* "<= count" because sqlite also sends the id of the entry, with type 0 */
    for (i = 0; i <= count; i++) {
      const char *name = sqlite3_column_name(stmt, i);
      id value = (name != NULL) ? SQLiteColumnValue(stmt, i) : nil;

      if (value != nil) {
        [row setObject: value forKey: [NSString stringWithUTF8String: name]];
      }
    }
    [rows addObject: row];
  }
  return rows;
}

@implementation SQLite

- (void)dealloc
{
  [self closeDb];
  RELEASE (preparedStatements);
  [super dealloc];
}

- (id)init
{
  self = [super init];
  
  if (self) {
    preparedStatements = [NSMutableDictionary new];
    db = NULL;
    fm = [NSFileManager defaultManager];
  }

  return self;
}

- (BOOL)opendbAtPath:(NSString *)path
               isNew:(BOOL *)isnew
{
  *isnew = ([fm fileExistsAtPath: path] == NO);

  if (db == NULL) {
    NSArray *components = [path pathComponents];
    unsigned count = [components count];
    NSString *dbname = [components objectAtIndex: count - 1];
    NSString *dbpath = [NSString string];
    unsigned i;

    for (i = 0; i < (count - 1); i++) {
      NSString *dir = [components objectAtIndex: i];
      BOOL isdir;    
      
      dbpath = [dbpath stringByAppendingPathComponent: dir];
      
      if (([fm fileExistsAtPath: dbpath isDirectory: &isdir] &isdir) == NO) {
        if ([fm createDirectoryAtPath: dbpath attributes: nil] == NO) { 
          return NO;
        }
      }
    }

    dbpath = [dbpath stringByAppendingPathComponent: dbname];
    
    if (sqlite3_open([dbpath fileSystemRepresentation], &db) != SQLITE_OK) {
		  return NO;	    
    }
  
    return YES;
  }
  
  return NO;
}

- (void)closeDb
{
  /* sqlite3_close() refuses, and leaks the connection, while any of its
   * statements is not finalized, which a statement still in an autorelease
   * pool is not; the v2 call closes it once the last one is. */
  [preparedStatements removeAllObjects];
  if (db != NULL) {
    sqlite3_close_v2(db);
    db = NULL;
  }
}

- (sqlite3 *)db
{
  return db;
}

- (BOOL)executeSimpleQuery:(NSString *)query
{
  char *err;

  if (sqlite3_exec(db, [query UTF8String], NULL, 0, &err) != SQLITE_OK) {
    
    if (err != NULL) {
      sqlite3_free(err); 
    }
      
    return NO;    
  }

  return YES;
}

- (BOOL)executeQuery:(NSString *)query
{
  const char *qbuff = [query UTF8String];
  struct sqlite3_stmt *stmt;
  BOOL done;

  if (sqlite3_prepare(db, qbuff, strlen(qbuff), &stmt, NULL) != SQLITE_OK) {
    return NO;
  }
  done = (SQLiteStepWaitingIfBusy(stmt) == SQLITE_DONE);
  sqlite3_finalize(stmt);
  return done;
}

- (NSArray *)resultsOfQuery:(NSString *)query
{
  const char *qbuff = [query UTF8String];
  struct sqlite3_stmt *stmt;
  NSArray *rows;

  if (sqlite3_prepare(db, qbuff, strlen(qbuff), &stmt, NULL) != SQLITE_OK) {
    return [NSArray array];
  }
  rows = rowsOfStatement(stmt);
  sqlite3_finalize(stmt);
  return rows;
}

- (int)getIntEntry:(NSString *)query
{
  NSArray *result = [self resultsOfQuery: query];

  if ([result count]) {
    return [[[[result objectAtIndex: 0] allValues] objectAtIndex: 0] intValue];
  }

  return INT_MAX;
}

- (BOOL)createFunctionWithName:(NSString *)fname
                argumentsCount:(int)nargs
                  userFunction:(void *)funct
{
  return (sqlite3_create_function(db, [fname UTF8String], nargs, 
                              SQLITE_UTF8, 0, funct, 0, 0) == SQLITE_OK);
}

- (int)lastInsertRowId
{
  return sqlite3_last_insert_rowid(db);
}

@end


@implementation SQLite (PreparedStatements)

- (id)statementForQuery:(NSString *)query
         withIdentifier:(id)identifier
               bindings:(int)firstTipe, ...
{
  SQLitePreparedStatement *statement = [preparedStatements objectForKey: identifier];

  if (statement == nil) {
    statement = [SQLitePreparedStatement statementWithQuery: query onDb: db];
    
    if (statement == nil) {
      return nil;
    }
    
    [preparedStatements setObject: statement forKey: identifier];
  }
  
  if ([statement expired] && ([statement prepare] == NO)) {
    [preparedStatements removeObjectForKey: identifier];
    return nil;
  }
  
  if (firstTipe != 0) {  
    int type = firstTipe;
    id name;
    va_list	ap;
    
    va_start(ap, firstTipe);   
  
    while (type != 0) {    
      name = va_arg(ap, id); 
      
      if (type == SQLITE_INTEGER) {
        if ([statement bindIntValue: va_arg(ap, int) forName: name] == NO) {
          va_end(ap);  
          [preparedStatements removeObjectForKey: identifier];
          return nil;
        }
      
      } else if (type == SQLITE_FLOAT) {
        if ([statement bindDoubleValue: va_arg(ap, double) forName: name] == NO) {
          va_end(ap);  
          [preparedStatements removeObjectForKey: identifier];
          return nil;
        }
      
      } else if (type == SQLITE_TEXT) {
        if ([statement bindTextValue: va_arg(ap, id) forName: name] == NO) {
          va_end(ap);  
          [preparedStatements removeObjectForKey: identifier];
          return nil;
        }

      } else if (type == SQLITE_BLOB) {
        if ([statement bindBlobValue: va_arg(ap, id) forName: name] == NO) {
          va_end(ap);  
          [preparedStatements removeObjectForKey: identifier];
          return nil;
        }
      
      } else {
        va_end(ap);  
        [preparedStatements removeObjectForKey: identifier];
        return nil;
      }
      
      type = va_arg(ap, int); 
    }
    
    va_end(ap); 
  }
  
  return statement;
}

- (BOOL)executeQueryWithStatement:(SQLitePreparedStatement *)statement
{
  BOOL done;

  if (statement == nil) {
    return NO;
  }
  done = (SQLiteStepWaitingIfBusy([statement handle]) == SQLITE_DONE);
  [statement reset];
  return done;
}

- (NSArray *)resultsOfQueryWithStatement:(SQLitePreparedStatement *)statement
{
  NSArray *rows;

  if (statement == nil) {
    return [NSArray array];
  }
  rows = rowsOfStatement([statement handle]);
  [statement reset];
  return rows;
}

- (int)getIntEntryWithStatement:(SQLitePreparedStatement *)statement
{
  NSArray *result = [self resultsOfQueryWithStatement: statement];

  if ([result count]) {
    return [[[[result objectAtIndex: 0] allValues] objectAtIndex: 0] intValue];
  }

  return INT_MAX;
}

@end


@implementation SQLitePreparedStatement

- (void)dealloc
{
  if (handle != NULL) {
    sqlite3_finalize(handle);
  }
  RELEASE (query);
  [super dealloc];
}

+ (id)statementWithQuery:(NSString *)aquery
                    onDb:(sqlite3 *)dbptr
{
  return TEST_AUTORELEASE ([[self alloc] initWithQuery: aquery onDb: dbptr]);
}
                    
- (id)initWithQuery:(NSString *)aquery 
               onDb:(sqlite3 *)dbptr
{
  self = [super init];

  if (self) {
    /* The values are bound, the text is SQL as it stands. */
    ASSIGN (query, aquery);
    db = dbptr;
    handle = NULL;
    
    if (sqlite3_prepare(db, [query UTF8String], -1, &handle, NULL) != SQLITE_OK) {
      DESTROY (self);
    }
  }
  
  return self;
}

- (BOOL)bindIntValue:(int)value 
             forName:(NSString *)name
{
  int index = sqlite3_bind_parameter_index(handle, [name UTF8String]);

  if (index != 0) {
    return (sqlite3_bind_int(handle, index, value) == SQLITE_OK);
  }
  
  return NO;
}

- (BOOL)bindDoubleValue:(double)value 
                forName:(NSString *)name
{
  int index = sqlite3_bind_parameter_index(handle, [name UTF8String]);

  if (index != 0) {
    return (sqlite3_bind_double(handle, index, value) == SQLITE_OK);
  }
  
  return NO;
}

- (BOOL)bindTextValue:(NSString *)value 
              forName:(NSString *)name
{
  int index = sqlite3_bind_parameter_index(handle, [name UTF8String]);

  if (index != 0) {
    return (sqlite3_bind_text(handle, index, [value UTF8String], -1, SQLITE_TRANSIENT) == SQLITE_OK);
  }

  return NO;
}

- (BOOL)bindBlobValue:(NSData *)value 
              forName:(NSString *)name
{
  int index = sqlite3_bind_parameter_index(handle, [name UTF8String]);

  if (index != 0) {
    const void *bytes = [value bytes];
    return (sqlite3_bind_blob(handle, index, bytes, [value length], SQLITE_TRANSIENT) == SQLITE_OK);
  }

  return NO;
}

- (BOOL)expired
{
  return (sqlite3_expired(handle) != 0);
}

- (BOOL)prepare
{
  if (sqlite3_prepare(db, [query UTF8String], -1, &handle, NULL) != SQLITE_OK) {
    return NO;
  }

  return YES;
}

- (BOOL)reset
{
  return (sqlite3_reset(handle) == SQLITE_OK);
}

- (BOOL)finalizeStatement
{
  int err = sqlite3_finalize(handle);

  if (err == SQLITE_OK) {
    handle = NULL;
    return YES;
  }
  
  return NO;
}

- (NSString *)query
{
  return query;
}

- (sqlite3_stmt *)handle
{
  return handle;
}

@end


NSString *stringForQuery(NSString *str)
{
	NSRange range, subRange;
	NSMutableString *querystr;

  range = NSMakeRange(0, [str length]);
	subRange = [str rangeOfString: @"'" options: NSLiteralSearch range: range];
	
  if (subRange.location == NSNotFound) {
		return str;
	}
  
	querystr = [NSMutableString stringWithString: str];
  
	while ((subRange.location != NSNotFound) && (range.length > 0)) {
		subRange = [querystr rangeOfString: @"'" 
                               options: NSLiteralSearch 
                                 range: range];
		
    if (subRange.location != NSNotFound) {
			[querystr replaceCharactersInRange: subRange withString: @"''"];
		}
    
		range.location = subRange.location + 2;
	  
    if ([querystr length] < range.location) {
      range.length = 0;
    } else {
      range.length = [querystr length] - range.location;
    }
  }
  
	return querystr;
}

NSString *stringForGlob(NSString *str)
{
  NSMutableString *pattern = [NSMutableString stringWithCapacity: [str length]];
  NSUInteger i;

  for (i = 0; i < [str length]; i++) {
    unichar c = [str characterAtIndex: i];

    if (c == '*' || c == '?' || c == '[') {
      [pattern appendFormat: @"[%C]", c];
    } else {
      [pattern appendFormat: @"%C", c];
    }
  }

  return pattern;
}











