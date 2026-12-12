/* GMDSSQLFunctions.h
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

/* SQL functions the metadata database's triggers and queries call, shared
 * by gmds, which answers queries, and mdextractor, which fills the
 * database; both register them on their connection under the same names. */

#ifndef GMDS_SQL_FUNCTIONS_H
#define GMDS_SQL_FUNCTIONS_H

#include <sqlite3.h>

/* pathExists(path): 1 when a file is at path, 0 otherwise. */
void GMDSPathExists(sqlite3_context *context, int argc, sqlite3_value **argv);

/* pathMoved(oldbase, newbase, oldpath): oldpath with its leading oldbase
 * replaced by newbase, for the paths under a folder that was moved. */
void GMDSPathMoved(sqlite3_context *context, int argc, sqlite3_value **argv);

/* timeStamp(): now, as seconds since the reference date. */
void GMDSTimeStamp(sqlite3_context *context, int argc, sqlite3_value **argv);

#endif
