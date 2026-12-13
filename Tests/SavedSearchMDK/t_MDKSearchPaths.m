/* t_MDKSearchPaths.m - a search limited to folders finds what is in those
 * folders whatever their names hold: a quote used to break the SQL, and
 * GLOB wildcards ("*", "?", "[") let other folders' items in.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "MDKQuery.h"
#import "SQLite.h"
#import "Testing.h"
#include <sqlite3.h>

static sqlite3 *db;

/* The paths the restriction to folders lets through, in order. */
static NSArray *found(NSArray *folders)
{
  NSString *sql = [NSString
      stringWithFormat:@"SELECT path FROM paths WHERE %@ ORDER BY path",
                       MDKSQLForPathsInside(@"paths.path", folders)];
  NSMutableArray *paths = [NSMutableArray array];
  sqlite3_stmt *stmt;

  if (sqlite3_prepare_v2(db, [sql UTF8String], -1, &stmt, NULL) != SQLITE_OK) {
    return nil;
  }
  while (sqlite3_step(stmt) == SQLITE_ROW) {
    [paths addObject:[NSString stringWithUTF8String:(const char *)sqlite3_column_text(stmt, 0)]];
  }
  sqlite3_finalize(stmt);
  return paths;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSArray *rows = @[
    @"/a/Bob's", @"/a/Bob's/x", @"/a/Bobs/x", @"/a/B*", @"/a/B*/y", @"/a/B?", @"/a/B?/z",
    @"/a/Bx/z", @"/a/[x]", @"/a/[x]/w", @"/a/x/w"
  ];
  NSString *row;

  sqlite3_open(":memory:", &db);
  sqlite3_exec(db, "CREATE TABLE paths (path TEXT)", NULL, NULL, NULL);
  for (row in rows) {
    sqlite3_stmt *stmt;

    sqlite3_prepare_v2(db, "INSERT INTO paths VALUES (?)", -1, &stmt, NULL);
    sqlite3_bind_text(stmt, 1, [row UTF8String], -1, SQLITE_TRANSIENT);
    sqlite3_step(stmt);
    sqlite3_finalize(stmt);
  }

  PASS_EQUAL(found(@[ @"/a/Bob's" ]), (@[ @"/a/Bob's", @"/a/Bob's/x" ]),
             "a folder with a quote in its name finds what is in it");
  PASS_EQUAL(found(@[ @"/a/B*" ]), (@[ @"/a/B*", @"/a/B*/y" ]),
             "a \"*\" in a folder name matches itself alone");
  PASS_EQUAL(found(@[ @"/a/B?" ]), (@[ @"/a/B?", @"/a/B?/z" ]),
             "a \"?\" in a folder name matches itself alone");
  PASS_EQUAL(found(@[ @"/a/[x]" ]), (@[ @"/a/[x]", @"/a/[x]/w" ]),
             "brackets in a folder name match themselves alone");
  PASS_EQUAL(found((@[ @"/a/Bob's", @"/a/[x]" ])),
             (@[ @"/a/Bob's", @"/a/Bob's/x", @"/a/[x]", @"/a/[x]/w" ]),
             "several folders find what is in any of them");

  PASS_EQUAL(stringForGlob(@"a*b?c[d]e"), @"a[*]b[?]c[[]d]e",
             "a pattern for a name matches that name alone");

  sqlite3_close(db);
  [arp release];
  return 0;
}
