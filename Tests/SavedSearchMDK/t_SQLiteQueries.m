/* t_SQLiteQueries.m - the indexer's SQLite wrapper runs statements to their
 * end and reads their rows, column types intact, both for plain queries and
 * for prepared, bound ones.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */
#import <Foundation/Foundation.h>
#import "SQLite.h"
#import "Testing.h"
#include <sqlite3.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"t_SQLiteQueries.db"];
  SQLite *sql = [SQLite new];
  NSArray *rows;
  id statement;
  BOOL isNew;

  [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
  PASS([sql opendbAtPath:path isNew:&isNew] && isNew, "a new database opens");
  PASS([sql executeQuery:@"CREATE TABLE t (i INTEGER, f REAL, s TEXT, b BLOB)"],
       "a statement without rows runs to its end");
  PASS([sql executeQuery:@"INSERT INTO t VALUES (7, 1.5, 'seven', x'0102')"], "a row is inserted");
  PASS([sql executeQuery:@"INSERT INTO nowhere VALUES (1)"] == NO,
       "a statement that does not compile fails");

  rows = [sql resultsOfQuery:@"SELECT i, f, s, b FROM t"];
  PASS([rows count] == 1, "the row is read back");
  PASS_EQUAL([[rows lastObject] objectForKey:@"i"], [NSNumber numberWithInt:7], "integers stay integers");
  PASS_EQUAL([[rows lastObject] objectForKey:@"f"], [NSNumber numberWithDouble:1.5], "reals stay reals");
  PASS_EQUAL([[rows lastObject] objectForKey:@"s"], @"seven", "text stays text");
  PASS([[[rows lastObject] objectForKey:@"b"] length] == 2, "blobs stay blobs");
  PASS([[sql resultsOfQuery:@"SELECT * FROM nowhere"] count] == 0,
       "a query that does not compile reads no rows");
  PASS([sql getIntEntry:@"SELECT COUNT(*) FROM t"] == 1, "a single number is read directly");

  statement = [sql statementForQuery:@"INSERT INTO t (i, s) VALUES (:i, :s)"
                      withIdentifier:@"insert"
                            bindings:SQLITE_INTEGER, @":i", 8, SQLITE_TEXT, @":s", @"eight", 0];
  PASS([sql executeQueryWithStatement:statement], "a bound statement runs to its end");
  statement = [sql statementForQuery:@"INSERT INTO t (i, s) VALUES (:i, :s)"
                      withIdentifier:@"insert"
                            bindings:SQLITE_INTEGER, @":i", 9, SQLITE_TEXT, @":s", @"nine", 0];
  PASS([sql executeQueryWithStatement:statement], "and runs again once reset");

  statement = [sql statementForQuery:@"SELECT s FROM t WHERE i > :i ORDER BY i"
                      withIdentifier:@"select"
                            bindings:SQLITE_INTEGER, @":i", 7, 0];
  rows = [sql resultsOfQueryWithStatement:statement];
  PASS_EQUAL([rows valueForKey:@"s"], (@[ @"eight", @"nine" ]), "a bound query reads every row");
  rows = [sql resultsOfQueryWithStatement:statement];
  PASS([rows count] == 2, "and reads them again once reset");

  [sql closeDb];
  [sql release];
  [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
  [arp release];
  return 0;
}
