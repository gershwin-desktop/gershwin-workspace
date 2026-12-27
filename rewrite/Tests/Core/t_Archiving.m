/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Archives (S-OPS-701 to S-OPS-706): which files are archives, the names
 * Compress and Extract give, the tools' commands, the members refused and
 * how the tools' words are read. */

#import "CoreTestSupport.h"
#import "GWArchiving.h"
#import "Testing.h"
#include <sys/stat.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-OPS-702 which files are archives")
  for (NSString *name in @[
         @"a.zip", @"a.ZIP", @"a.iso", @"a.tar", @"a.tar.gz", @"a.tgz", @"a.tar.xz", @"a.7z",
         @"a.rar", @"a.tar.zst", @"a.tbz2", @"a.cpio"
       ]) {
    PASS(GWArchiveKindOfPath(name) == GWArchiveKindArchive, "%s holds items", [name UTF8String]);
  }
  for (NSString *name in @[ @"a.txt.gz", @"a.gz", @"b.bz2", @"c.xz", @"d.zst", @"e.lzma" ]) {
    PASS(GWArchiveKindOfPath(name) == GWArchiveKindCompressedFile, "%s is one compressed file",
         [name UTF8String]);
    PASS(GWIsArchivePath(name), "%s is offered for Extract", [name UTF8String]);
  }
  for (NSString *name in @[ @"a.txt", @"a.jar", @"a.deb", @"a.img", @"a.dmg", @"zip", @".zip" ]) {
    PASS(!GWIsArchivePath(name), "%s is not", [name UTF8String]);
  }
  END_SET("S-OPS-702 which files are archives")

  START_SET("S-OPS-703 output names")
  PASS_EQUAL(GWArchiveFolderName(@"/x/a.tar.gz"), @"a", "both extensions of a.tar.gz go");
  PASS_EQUAL(GWArchiveFolderName(@"/x/a.tgz"), @"a", "a.tgz gives a");
  PASS_EQUAL(GWArchiveFolderName(@"/x/b.c.zip"), @"b.c", "only the archive's extension goes");
  PASS_EQUAL(GWArchiveFolderName(@"/x/notes.txt.gz"), @"notes.txt",
             "a compressed file gives the file it holds");
  PASS_EQUAL(GWArchiveFolderName(@"/x/sp ace \u00fc.zip"), @"sp ace \u00fc",
             "spaces and accents are kept");
  PASS_EQUAL(GWArchiveNameForItems(@[ @"Report" ]), @"Report.zip", "one item: its name");
  PASS_EQUAL(GWArchiveNameForItems(@[ @"a.txt" ]), @"a.txt.zip", "the whole name, extension too");
  PASS_EQUAL(GWArchiveNameForItems(@[ @"a", @"b" ]), @"Archive.zip", "several: Archive.zip");
  NSSet *taken = [NSSet setWithObjects:@"Archive.zip", @"Archive 2.zip", @"box", @"a.b", nil];
  BOOL (^isTaken)(NSString *) = ^BOOL(NSString *candidate) {
    return [taken containsObject:candidate];
  };
  PASS_EQUAL(GWArchiveFreeName(@"Archive.zip", NO, isTaken), @"Archive 3.zip",
             "an archive is numbered before its extension");
  PASS_EQUAL(GWArchiveFreeName(@"box", YES, isTaken), @"box 2", "a folder is numbered");
  PASS_EQUAL(GWArchiveFreeName(@"a.b", YES, isTaken), @"a.b 2", "a folder keeps its whole name");
  PASS_EQUAL(GWArchiveFreeName(@"new.zip", NO, isTaken), @"new.zip", "a free name stays");
  END_SET("S-OPS-703 output names")

  START_SET("S-OPS-704 members that would leave the folder")
  for (NSString *member in @[ @"a.txt", @"one/a.txt", @"./c.txt", @"one/", @"..a", @"a..b/c" ]) {
    PASS(GWArchiveMemberIsSafe(member), "%s is written", [member UTF8String]);
  }
  for (NSString *member in
       @[ @"../evil", @"/etc/passwd", @"a/../../b", @"..", @"a/..", @"", @"//x", @"a/../b" ]) {
    PASS(!GWArchiveMemberIsSafe(member), "%s is refused", [member UTF8String]);
  }
  END_SET("S-OPS-704 members that would leave the folder")

  START_SET("S-OPS-705 commands")
  PASS_EQUAL(GWArchiveCompressArguments(@"/t/o.zip", nil),
             (@[ @"--format", @"zip", @"--null", @"-n", @"-T", @"-", @"-cvf", @"/t/o.zip" ]),
             "compress reads NUL-ended names, so a name is never an option, each item alone");
  PASS_EQUAL([GWArchiveCompressArguments(@"/t/o.zip", @"/s/m.tar") lastObject], @"@/s/m.tar",
             "S-OPS-709 the companions come from an archive of their own");
  PASS_EQUAL(GWArchiveCompanionMember(@"a b"), @"__MACOSX/._a b",
             "S-OPS-709 a top item's companion is at the top of __MACOSX");
  PASS_EQUAL(GWArchiveCompanionMember(@"p/s/f.txt"), @"__MACOSX/p/s/._f.txt",
             "S-OPS-709 a deeper one in its folder below __MACOSX");
  PASS_EQUAL(GWArchiveListArguments(@"/t/-a.zip"), (@[ @"-tvf", @"/t/-a.zip" ]),
             "list names members with sizes");
  PASS_EQUAL(GWArchiveExtractArguments(@"/t/a b.zip", @"/t/.x"),
             (@[ @"-xvf", @"/t/a b.zip", @"-C", @"/t/.x" ]), "extract writes into the folder");
  PASS_EQUAL(GWArchiveDecompressArguments(@"/t/a.gz"), (@[ @"-dc", @"/t/a.gz" ]),
             "a compressed file goes to the standard output");
  PASS_EQUAL(GWArchiveDecompressorName(@"a.txt.gz"), @"gzip", "gz: gzip");
  PASS_EQUAL(GWArchiveDecompressorName(@"a.bz2"), @"bzip2", "bz2: bzip2");
  PASS_EQUAL(GWArchiveDecompressorName(@"a.XZ"), @"xz", "xz: xz");
  PASS_EQUAL(GWArchiveDecompressorName(@"a.zst"), @"zstd", "zst: zstd");
  PASS_EQUAL(GWArchiveDecompressorName(@"a.lzma"), @"xz", "lzma: xz");
  PASS(GWArchiveDecompressorName(@"a.zip") == nil, "a zip has none");
  PASS_EQUAL([GWArchiveToolEnvironment() objectForKey:@"LC_ALL"], @"C",
             "the tools speak the C locale");

  NSString *root = MakeTempFolder();
  NSString *bin = [root stringByAppendingPathComponent:@"bin"];
  [[NSFileManager defaultManager] createDirectoryAtPath:bin
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSString *fake = [bin stringByAppendingPathComponent:@"bsdtar"];
  [@"#!/bin/sh\n" writeToFile:fake atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  chmod([fake fileSystemRepresentation], 0755);
  PASS_EQUAL(GWArchiveToolPath(@"bsdtar", @[ @"/nonexistent", bin ]), fake,
             "the tool is found where it is installed");
  PASS(GWArchiveToolPath(@"gw-no-such-tool", @[ bin ]) == nil, "a missing tool is nil");
  chmod([fake fileSystemRepresentation], 0644);
  PASS(GWArchiveToolPath(@"bsdtar", @[ bin ]) == nil, "a file that cannot run is no tool");
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("S-OPS-705 commands")

  START_SET("S-OPS-706 reading the tools")
  NSMutableString *pending = [NSMutableString string];
  NSMutableString *errors = [NSMutableString string];
  NSArray *done = GWArchiveTakeProgressLines(pending, @"x one/\nx one/a.t", 'x', errors);
  PASS_EQUAL(done, @[ @"one/" ], "a finished line is a finished member");
  PASS_EQUAL(pending, @"x one/a.t", "an unfinished line waits");
  done =
      GWArchiveTakeProgressLines(pending, @"xt\nbsdtar: Damaged\nx sp ace \u00fc\n", 'x', errors);
  PASS_EQUAL(done, (@[ @"one/a.txt", @"sp ace \u00fc" ]), "lines are joined across chunks");
  PASS([errors rangeOfString:@"Damaged"].location != NSNotFound, "other lines are errors");
  done = GWArchiveTakeProgressLines(pending, @"a c.txt\n", 'a', errors);
  PASS_EQUAL(done, @[ @"c.txt" ], "compress names with a");

  NSString *name = nil;
  unsigned long long size = 0;
  PASS(GWArchiveParseListLine(@"-rw-rw-r--  0 1007   1007     150000 Dec 25 04:06 one/a b.txt",
                              &name, &size) &&
           [name isEqual:@"one/a b.txt"] && size == 150000,
       "a listed member gives its name and size");
  PASS(GWArchiveParseListLine(@"drwxr-xr-x  0 root   wheel        0 Jan  1  1980 top/", &name,
                              &size) &&
           [name isEqual:@"top/"] && size == 0,
       "a folder from long ago");
  PASS(GWArchiveParseListLine(@"lrwxrwxrwx  0 0      0            0 Dec 25 04:06 l -> /etc", &name,
                              &size) &&
           [name isEqual:@"l"],
       "a link is named without its target");
  PASS(!GWArchiveParseListLine(@"bsdtar: Error opening archive", &name, &size),
       "an error is no member");

  PASS([GWArchiveFailureReason(@"x pw/s.txt: Incorrect passphrase\nbsdtar: Error exit")
           rangeOfString:@"password"]
               .location != NSNotFound,
       "a password archive says so");
  PASS([GWArchiveFailureReason(@"bsdtar: Error opening archive: Unrecognized archive format")
           rangeOfString:@"Unrecognized archive format"]
               .location != NSNotFound,
       "otherwise the tool's own words are given");
  PASS([GWArchiveFailureReason(@"") length] > 0, "a silent failure still has a reason");
  END_SET("S-OPS-706 reading the tools")

  START_SET("distribution tools")
  NSString *libraries = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
  [[NSFileManager defaultManager] createDirectoryAtPath:libraries
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  PASS_EQUAL(GWArchiveDistributionCommand(@"/usr/bin/unar", @[ @"a" ], @[ libraries ]),
             (@[ @"/usr/bin/unar", @"a" ]), "as it is where nothing would be confused");
  [[NSData data] writeToFile:[libraries stringByAppendingPathComponent:@"libgnustep-base.so.1.31"]
                  atomically:NO];
  PASS_EQUAL(GWArchiveDistributionCommand(@"/usr/bin/unar", @[ @"a" ], @[ libraries ]), (@[
               @"/usr/bin/env", [@"LD_LIBRARY_PATH=" stringByAppendingString:libraries],
               @"LD_PRELOAD=", @"/usr/bin/unar", @"a"
             ]),
             "the distribution's unar gets the distribution's libraries");
  PASS_EQUAL(GWArchiveDistributionCommand(@"/System/Library/Tools/unar", @[], @[ libraries ]),
             (@[ @"/System/Library/Tools/unar" ]), "the desktop's own build does not");
  [[NSFileManager defaultManager] removeItemAtPath:libraries error:NULL];
  END_SET("distribution tools")

  [pool release];
  return 0;
}
