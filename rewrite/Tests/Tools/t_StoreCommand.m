/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The dsutil command (S-VIEW-390 to S-VIEW-397): its commands, what they
 * print, their exit status, and that what it writes is what the folder
 * windows read (GWDSStore, GWFolderViewState). */

#include "../../Tools/GWStoreCommand.m"
#import "Testing.h"
#import <GWCore/GWDSStore.h>
#import <GWCore/GWFolderViewState.h>
#include <unistd.h>

static NSString *Out, *Err;

static int Run(NSString *cwd, NSArray *args)
{
  NSMutableString *o = [NSMutableString string];
  NSMutableString *e = [NSMutableString string];
  int status = GWStoreCommandRun(args, cwd, o, e);
  Out = o;
  Err = e;
  return status;
}

static BOOL Has(NSString *text, NSString *part)
{
  return [text rangeOfString:part].location != NSNotFound;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_StoreCommand-%d", (int)getpid()]]
      stringByStandardizingPath];
  NSString *folder = [root stringByAppendingPathComponent:@"Folder"];
  NSString *store = [folder stringByAppendingPathComponent:@".DS_Store"];
  [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
  /* Positions count only for items the folder holds (S-VIEW-034). */
  [fm createFileAtPath:[folder stringByAppendingPathComponent:@"a.txt"]
              contents:nil
            attributes:nil];

  START_SET("S-VIEW-390 usage and errors")
  PASS(Run(root, @[]) == 1 && [Err hasPrefix:@"usage: dsutil"],
       "no command prints the usage, status 1");
  PASS(Run(root, @[ @"--help" ]) == 0 && [Out hasPrefix:@"usage: dsutil"], "--help succeeds");
  PASS(Run(root, @[ @"bogus", @"x" ]) == 1 && [Err hasPrefix:@"dsutil: unknown command bogus"],
       "an unknown command fails");
  PASS(Run(root, @[ @"get-pos", @"Folder" ]) == 1 && Has(Err, @"get-pos needs more arguments"),
       "too few arguments fail");
  PASS(Run(root, @[ @"list", @"Folder" ]) == 1 && Has(Err, @"No such file"),
       "reading a store that is not there fails");
  [@"not a store" writeToFile:store atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  PASS(Run(root, @[ @"set-pos", @"Folder", @"a", @"1", @"2" ]) == 1 &&
           Has(Err, @"not a valid store file"),
       "a file that is no store is never replaced");
  PASS(Run(root, @[ @"validate", @"Folder" ]) == 1 && Has(Out, @"not a valid store file"),
       "validate says so with status 1");
  [fm removeItemAtPath:store error:NULL];
  END_SET("S-VIEW-390 usage and errors")

  START_SET("S-VIEW-391 create, list, validate, files, dump")
  PASS(Run(folder, @[ @"create", @".DS_Store" ]) == 0 && [fm fileExistsAtPath:store],
       "create writes a store, relative to the current folder");
  PASS([[GWDSStore storeAtPath:store] isEmpty], "and it is empty");
  PASS(Run(root, @[ @"set-pos", @"Folder", @"a.txt", @"100", @"200" ]) == 0,
       "a folder names its store");
  Run(root, @[ @"set-comment", store, @"a.txt", @"hello there" ]);
  Run(root, @[ @"set-pos", store, @"b.png", @"300", @"40" ]);
  PASS(Run(folder, @[ @"list" ]) == 0 && Has(Out, @"3 records in") && Has(Out, @"a.txt") &&
           Has(Out, @"Iloc (blob)") && Has(Out, @"cmmt (ustr)"),
       "list without a store reads the current folder's");
  PASS(Run(root, @[ @"validate", store ]) == 0 && Has(Out, @"a valid store file") &&
           Has(Out, @"blob: 2") && Has(Out, @"ustr: 1"),
       "validate counts the records by type");
  PASS(Run(root, @[ @"files", store ]) == 0 && Has(Out, @"a.txt (2 records)") &&
           Has(Out, @"b.png (1 records)"),
       "files lists each name with its records");
  PASS(Run(root, @[ @"dump", store ]) == 0 && Has(Out, @"Iloc (blob): (100, 200)") &&
           Has(Out, @"cmmt (ustr): \"hello there\""),
       "dump shows each value as a person reads it");
  PASS(Run(root, @[ @"info", store ]) == 0 && Has(Out, @"Records: 3") && Has(Out, @"Names: 2"),
       "info counts records and names");
  END_SET("S-VIEW-391 create, list, validate, files, dump")

  START_SET("S-VIEW-392 icon positions are the windows' positions")
  PASS(Run(root, @[ @"get-pos", store, @"a.txt" ]) == 0 &&
           [Out isEqualToString:@"Icon position of a.txt: (100, 200)\n"],
       "get-pos prints the stored center");
  PASS(Run(root, @[ @"get-pos", store, @"zz" ]) == 1 && Has(Err, @"zz has no icon position"),
       "a name without a position fails");
  PASS(Run(root, @[ @"set-pos", store, @"a.txt", @"x", @"1" ]) == 1, "a position must be numbers");
  GWFolderViewState *state = [[[GWFolderViewState alloc] initWithFolder:folder
                                                                spatial:YES
                                                               defaults:nil] autorelease];
  PASS(NSEqualPoints([[state.iconPositions objectForKey:@"a.txt"] pointValue],
                     NSMakePoint(100, 200)),
       "a folder window reads the position dsutil wrote");
  PASS(Run(root, @[ @"summary", store ]) == 0 && Has(Out, @"a.txt: (100, 200)"),
       "summary lists the positions");
  PASS(Run(root, @[ @"Folder" ]) == 0 && [Out hasPrefix:@"Summary of"],
       "a bare folder is its summary");
  END_SET("S-VIEW-392 icon positions are the windows' positions")

  START_SET("S-VIEW-393 background")
  PASS(Run(root, @[ @"get-bg", store ]) == 0 && [Out isEqualToString:@"Background: default\n"],
       "a store without a background has the default");
  PASS(Run(root, @[ @"set-bg-color", store, @"0.9", @"0.8", @"1.0" ]) == 0 &&
           [Out isEqualToString:@"Background: color 0.900 0.800 1.000\n"],
       "set-bg-color says what it stored");
  NSDictionary *icons = [[GWDSStore storeAtPath:store] plistForName:@"." code:@"icvp"];
  PASS([[icons objectForKey:@"backgroundType"] intValue] == 1 &&
           [[icons objectForKey:@"backgroundColorGreen"] doubleValue] == 0.8 &&
           [icons objectForKey:@"gridSpacing"] != nil,
       "the color is in the icon view record the windows read, with its full key set");
  PASS(Run(root, @[ @"set-bg-color", store, @"2", @"0", @"0" ]) == 1, "components above 1 fail");
  NSString *picture = [root stringByAppendingPathComponent:@"back.png"];
  [@"png" writeToFile:picture atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  NSString *expected = [NSString stringWithFormat:@"Background: picture %@\n", picture];
  PASS(Run(root, @[ @"set-bg-image", store, @"back.png" ]) == 0 && [Out isEqualToString:expected],
       "set-bg-image stores the picture as an alias that resolves to it");
  PASS(Run(root, @[ @"remove-bg", store ]) == 0 && [Out isEqualToString:@"Background: default\n"],
       "remove-bg goes back to the default");
  GWDSStore *legacy = [GWDSStore storeAtPath:store];
  uint8_t bytes[] = { 0, 0, 0, 12, 'C', 'l', 'r', 'B', 0xff, 0xff, 0, 0, 0, 0, 0, 0 };
  [legacy removeRecordsForName:@"." codes:[NSSet setWithObject:@"icvp"]];
  [legacy setRecord:[[[GWDSRecord alloc] initWithName:@"."
                                                 code:@"BKGD"
                                                 type:@"blob"
                                                value:[NSData dataWithBytes:bytes
                                                                     length:16]] autorelease]];
  [legacy writeToPath:store];
  PASS(Run(root, @[ @"get-bg", store ]) == 0 &&
           [Out isEqualToString:@"Background: color 1.000 0.000 0.000\n"],
       "the older background record is read when there is no icon view record");
  END_SET("S-VIEW-393 background")

  START_SET("S-VIEW-394 view style and options")
  PASS(Run(root, @[ @"get-view", store ]) == 0 && [Out isEqualToString:@"View style: not set\n"],
       "no view style is not set");
  PASS(Run(root, @[ @"set-view", store, @"list" ]) == 0 &&
           [Out isEqualToString:@"View style: list (Nlsv)\n"],
       "set-view stores the style code");
  PASS(Run(root, @[ @"set-view", store, @"tiles" ]) == 1, "an unknown style fails");
  PASS(Run(root, @[ @"set-iconsize", store, @"48" ]) == 0 &&
           [Out isEqualToString:@"Icon size: 48\n"],
       "set-iconsize");
  PASS(Run(root, @[ @"set-iconsize", store, @"8" ]) == 1, "an icon size below 16 fails");
  PASS(Run(root, @[ @"get-iconsize", store ]) == 0 && [Out isEqualToString:@"Icon size: 48\n"],
       "get-iconsize");
  PASS(Run(root, @[ @"set-labelpos", store, @"right" ]) == 0 &&
           Run(root, @[ @"get-labelpos", store ]) == 0 &&
           [Out isEqualToString:@"Label position: right\n"],
       "choices are stored and read back as their words");
  PASS(Run(root, @[ @"set-toolbar", store, @"0" ]) == 0 &&
           Run(root, @[ @"get-toolbar", store ]) == 0 && [Out isEqualToString:@"Show toolbar: 0\n"],
       "switches are 0 and 1");
  PASS(Run(root, @[ @"get-sortby", store ]) == 0 && [Out isEqualToString:@"Sort by: none\n"],
       "a value of the default record reads as stored");
  PASS(Run(root, @[ @"set-column-width", store, @"date", @"150" ]) == 0 &&
           [Out isEqualToString:@"Column date width: 150\n"],
       "set-column-width");
  PASS(Run(root, @[ @"get-column-visible", store, @"comments" ]) == 0 &&
           [Out isEqualToString:@"Column comments visible: 0\n"],
       "get-column-visible");
  GWFolderViewState *state = [[[GWFolderViewState alloc] initWithFolder:folder
                                                                spatial:YES
                                                               defaults:nil] autorelease];
  PASS([state.storedViewStyle isEqualToString:@"list"] && [state iconSizeWithDefault:64] == 48 &&
           [[[[state option:@"columns" ofRecord:GWViewRecordList] objectForKey:@"dateModified"]
               objectForKey:@"width"] intValue] == 150,
       "a folder window reads the style, icon size and column width dsutil wrote");
  END_SET("S-VIEW-394 view style and options")

  START_SET("S-VIEW-395 records of a name")
  PASS(Run(root, @[ @"get-comment", store, @"a.txt" ]) == 0 &&
           [Out isEqualToString:@"Comment of a.txt: hello there\n"],
       "get-comment");
  PASS(Run(root, @[ @"fields", store, @"a.txt" ]) == 0 && Has(Out, @"  Iloc (blob)\n") &&
           Has(Out, @"  cmmt (ustr)\n"),
       "fields lists the codes of a name");
  PASS(Run(root, @[ @"set", store, @"a.txt", @"lg1S", @"long", @"42" ]) == 0 &&
           Run(root, @[ @"get", store, @"a.txt", @"lg1S" ]) == 0 &&
           [Out isEqualToString:@"a.txt lg1S (long): 42\n"],
       "set and get a long");
  PASS(Run(root, @[ @"set", store, @"a.txt", @"zzzz", @"blob", @"0aff" ]) == 0 &&
           [[[[GWDSStore storeAtPath:store] recordForName:@"a.txt" code:@"zzzz"] blob]
               isEqual:[NSData dataWithBytes:"\x0a\xff" length:2]],
       "a blob is given as hex digits");
  PASS(Run(root, @[ @"set", store, @"a.txt", @"zzzz", @"long", @"many" ]) == 1,
       "a value that is not of its type fails");
  PASS(Run(root, @[ @"remove", store, @"a.txt", @"zzzz" ]) == 0 &&
           [[GWDSStore storeAtPath:store] recordForName:@"a.txt" code:@"zzzz"] == nil,
       "remove drops the record");
  PASS(Run(root, @[ @"remove", store, @"a.txt", @"zzzz" ]) == 1,
       "removing what is not there fails");
  END_SET("S-VIEW-395 records of a name")

  [fm removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
