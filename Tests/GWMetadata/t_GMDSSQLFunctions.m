/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GMDSSQLFunctions - the SQL functions gmds and mdextractor both register
 * on their database connection, called through SQLite as the database's
 * triggers and queries call them. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "GMDSSQLFunctions.h"

#include <unistd.h>

static sqlite3 *db;

static NSString *textOf(const char *sql)
{
  sqlite3_stmt *stmt;
  NSString *result = nil;

  if (sqlite3_prepare_v2(db, sql, -1, &stmt, NULL) != SQLITE_OK) {
    return nil;
  }
  if (sqlite3_step(stmt) == SQLITE_ROW) {
    result = [NSString stringWithUTF8String:(const char *)sqlite3_column_text(stmt, 0)];
  }
  sqlite3_finalize(stmt);
  return result;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *sql;

  sqlite3_open(":memory:", &db);
  sqlite3_create_function(db, "pathExists", 1, SQLITE_UTF8, 0, GMDSPathExists, 0, 0);
  sqlite3_create_function(db, "pathMoved", 3, SQLITE_UTF8, 0, GMDSPathMoved, 0, 0);
  sqlite3_create_function(db, "timeStamp", 0, SQLITE_UTF8, 0, GMDSTimeStamp, 0, 0);

  PASS_EQUAL(textOf("SELECT pathMoved('/home/a', '/srv/b', '/home/a/docs/x.txt')"),
             @"/srv/b/docs/x.txt", "a path under a moved folder follows it");
  PASS_EQUAL(textOf("SELECT pathMoved('/home/a', '/h', '/home/a/x')"), @"/h/x",
             "a shorter new folder name gives a shorter path");
  PASS_EQUAL(textOf("SELECT pathMoved('/a', '/longer/name', '/a/x')"), @"/longer/name/x",
             "a longer new folder name gives a longer path");

  PASS_EQUAL(textOf("SELECT pathExists('/')"), @"1", "an existing path exists");
  sql = [NSString stringWithFormat:@"SELECT pathExists('/nonexistent-%d')", getpid()];
  PASS_EQUAL(textOf([sql UTF8String]), @"0", "a missing path does not");

  PASS([textOf("SELECT timeStamp()") doubleValue] > 0, "the time stamp is after the reference date");

  sqlite3_close(db);
  [arp release];
  return 0;
}
