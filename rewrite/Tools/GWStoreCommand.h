/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The dsutil command (S-VIEW-390 to S-VIEW-395): reads and changes a
 * folder's store file (.DS_Store) from a shell with the application's own
 * reader and writer (GWDSStore), so what it writes is what the folder
 * windows read.  The rules live here, apart from main, for the tests. */

#import <Foundation/Foundation.h>

/* Runs dsutil with arguments (without the program name) from directory
 * cwd; what it prints goes to output and errors.  Answers the exit
 * status. */
int GWStoreCommandRun(NSArray *arguments, NSString *cwd, NSMutableString *output,
                      NSMutableString *errors);
