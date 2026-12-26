/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The environment of launched programs, the check of their binaries, the
 * stderr tail and the early-exit decision (S-SHELL-101 to S-SHELL-132). */

#import "GWLaunchEnvironment.h"
#import "Testing.h"
#include <signal.h>
#include <sys/stat.h>
#include <unistd.h>

/* A 64-bit little-endian ELF header with the given ABI and machine, plus
 * an optional PT_NOTE program header carrying an ABI tag note. */
static NSData *ElfHeader(unsigned char klass, unsigned char order, unsigned char abi,
                         unsigned short machine, BOOL linuxNote)
{
  NSMutableData *data = [NSMutableData dataWithLength:4096];
  unsigned char *b = [data mutableBytes];
  b[0] = 0x7f;
  b[1] = 'E';
  b[2] = 'L';
  b[3] = 'F';
  b[4] = klass;
  b[5] = order;
  b[6] = 1;
  b[7] = abi;
  if (order == 1) {
    b[18] = machine & 0xff;
    b[19] = machine >> 8;
  }
  else {
    b[18] = machine >> 8;
    b[19] = machine & 0xff;
  }
  if (linuxNote && klass == 2 && order == 1) {
    /* e_phoff = 64, e_phentsize = 56 at 54, e_phnum = 1 at 56 */
    b[32] = 64;
    b[54] = 56;
    b[56] = 1;
    unsigned char *ph = b + 64;
    ph[0] = 4;    /* PT_NOTE */
    ph[8] = 0x80; /* p_offset = 0x80 */
    ph[32] = 32;  /* p_filesz */
    unsigned char *note = b + 0x80;
    note[0] = 4;  /* namesz */
    note[4] = 16; /* descsz */
    note[8] = 1;  /* NT_GNU_ABI_TAG */
    memcpy(note + 12, "GNU\0", 4);
    /* desc word 0 = 0: Linux */
  }
  return data;
}

static GWBinaryHost Host(unsigned char osABI, BOOL isLinux, unsigned short machine)
{
  GWBinaryHost host = { 2, 1, machine, osABI, isLinux };
  return host;
}

int main(void)
{
  @autoreleasepool {
    START_SET("scale variables (S-SHELL-101)")
    NSDictionary *v = GWScaleVariables(1.5);
    PASS([[v objectForKey:@"QT_SCALE_FACTOR"] isEqual:@"1.5"], "Qt gets the scale as it is");
    PASS_EQUAL([v objectForKey:@"WINIT_X11_SCALE_FACTOR"], @"1.5", "and so does winit");
    PASS([[v objectForKey:@"GDK_SCALE"] isEqual:@"2"], "GDK gets it rounded to a whole number");
    PASS([[GWScaleVariables(0.4) objectForKey:@"GDK_SCALE"] isEqual:@"1"],
         "GDK_SCALE is at least 1");
    PASS([GWScaleVariables(0) count] == 0, "no scale, no variables");
    PASS([GWScaleVariables(-2) count] == 0, "a negative scale adds nothing");
    END_SET("scale variables (S-SHELL-101)")

    START_SET("environment (S-SHELL-102 to S-SHELL-106)")
    NSString *present = NSTemporaryDirectory();
    NSString *absent = [present stringByAppendingPathComponent:@"no-such-folder-quokka"];
    NSArray *table = @[
      @{@"Requires" : @[ present ],
        @"Variables" : @{ @"GTK_MODULES" : @"menu", @"X_ONE" : @"1" }},
      @{@"Requires" : @[ present, absent ],
        @"Variables" : @{ @"QT_QPA_PLATFORMTHEME" : @"gs" }},
      @{@"Variables" : @{ @"ALWAYS" : @"yes" }},
      @"not a group",
      @{ @"Variables" : @"not a dictionary" },
    ];
    NSDictionary *base = @{
      @"DISPLAY" : @":7",
      @"DBUS_SESSION_BUS_ADDRESS" : @"unix:path=/x",
      @"X_ONE" : @"mine",
    };
    NSDictionary *env = GWLaunchEnvironment(base, table, 2.0);
    PASS([[env objectForKey:@"DISPLAY"] isEqual:@":7"], "display passes through");
    PASS([[env objectForKey:@"DBUS_SESSION_BUS_ADDRESS"] isEqual:@"unix:path=/x"],
         "session bus passes through");
    PASS([[env objectForKey:@"QT_SCALE_FACTOR"] isEqual:@"2"], "scale added");
    PASS([[env objectForKey:@"GTK_MODULES"] isEqual:@"menu"],
         "group with its path present applies");
    PASS([env objectForKey:@"QT_QPA_PLATFORMTHEME"] == nil,
         "group with a missing path changes nothing");
    PASS([[env objectForKey:@"ALWAYS"] isEqual:@"yes"], "group without requirements applies");
    PASS([[env objectForKey:@"X_ONE"] isEqual:@"mine"], "a variable already set is kept");
    NSDictionary *own = GWLaunchEnvironment(@{ @"QT_SCALE_FACTOR" : @"3" }, nil, 2.0);
    PASS([[own objectForKey:@"QT_SCALE_FACTOR"] isEqual:@"3"], "the caller's own scale wins");
    PASS([GWLaunchEnvironment(nil, nil, 1.0) isKindOfClass:[NSDictionary class]],
         "nil base is fine");

    table = @[
      @{@"Requires" : @[ present ],
        @"Lists" : @{ @"LD_PRELOAD" : @"/one.so" }},
      @{@"Lists" : @{ @"LD_PRELOAD" : @"/two.so", @"BAD" : @[ @"x" ] }},
      @{@"Requires" : @[ absent ],
        @"Lists" : @{ @"LD_PRELOAD" : @"/absent.so" }},
      @{ @"Lists" : @"not a dictionary" },
    ];
    env = GWLaunchEnvironment(@{}, table, 0);
    PASS_EQUAL(env, @{ @"LD_PRELOAD" : @"/two.so:/one.so" },
               "every value of a list is added, except those of an absent component");
    PASS_EQUAL(GWLaunchEnvironment(env, table, 0), env, "but none twice");
    env = GWLaunchEnvironment(@{ @"LD_PRELOAD" : @"/mine.so" }, table, 0);
    PASS_EQUAL([env objectForKey:@"LD_PRELOAD"], @"/two.so:/one.so:/mine.so",
               "and the caller's own list stays");
    END_SET("environment (S-SHELL-102 to S-SHELL-106)")

    START_SET("the table of the application (S-SHELL-103)")
    NSArray *shipped =
        [NSArray arrayWithContentsOfFile:@"../../Workspace/Resources/ToolkitEnvironment.plist"];
    NSUInteger preloads = 0;
    for (NSDictionary *group in shipped) {
      NSString *preload = [[group objectForKey:@"Lists"] objectForKey:@"LD_PRELOAD"];
      if (preload != nil) {
        preloads++;
        PASS([[group objectForKey:@"Requires"] containsObject:preload],
             "%s is only preloaded where it is installed", [preload UTF8String]);
      }
    }
    PASS(preloads == 4, "it names each preload");
    PASS_EQUAL([GWLaunchEnvironment(@{}, shipped, 0) objectForKey:@"MOZ_DEFAULT_PREFS"],
               @"pref(\"widget.gtk.global-menu.enabled\", true);", "and Mozilla's preference");
    {
      /* File dialogs go to the desktop through the toolkit modules
       * (S-PLAT-710); nothing may depend on a portal being there. */
      NSDictionary *all = GWLaunchEnvironmentFor(@{}, shipped, 0, NO, ^BOOL(NSString *path) {
        return YES;
      });
      PASS([all objectForKey:@"GTK_USE_PORTAL"] == nil && [all objectForKey:@"GDK_DEBUG"] == nil &&
               [[all objectForKey:@"MOZ_DEFAULT_PREFS"] rangeOfString:@"portal"].location ==
                   NSNotFound,
           "no switch sends file dialogs to a portal");
    }
    END_SET("the table of the application (S-SHELL-103)")

    START_SET("the menu modules on a given system (S-SHELL-103, S-SHELL-125)")
    /* The shipped table against a system made up here: only the modules,
     * the egui preload and the header-bar preload are installed. */
    NSArray *shipped =
        [NSArray arrayWithContentsOfFile:@"../../Workspace/Resources/ToolkitEnvironment.plist"];
    NSString *modules = @"/System/Library/Libraries/MenuIntegration";
    NSString *egui = @"/System/Library/Libraries/MenuIntegration/lib/libgad-egui.so";
    NSString *nocsd = @"/System/Library/Libraries/libgershwin-gtk-nocsd.so";
    NSSet *installed = [NSSet setWithObjects:modules, egui, nocsd, nil];
    GWPathExists exists = ^BOOL(NSString *path) {
      return [installed containsObject:path];
    };
    NSDictionary *base = @{ @"DISPLAY" : @":7", @"QT_QPA_PLATFORMTHEME" : @"kde" };
    NSDictionary *env = GWLaunchEnvironmentFor(base, shipped, 0, NO, exists);
    NSDictionary *expected = @{
      @"DISPLAY" : @":7",
      @"GTK_PATH" : modules,
      @"GTK_MODULES" : @"gtk-appmenu-do",
      @"QT_PLUGIN_PATH" : modules,
      @"QT_QPA_PLATFORMTHEME" : @"gad:kde",
      @"GIO_EXTRA_MODULES" : @"/System/Library/Libraries/MenuIntegration/gio/modules",
      @"LD_PRELOAD" : [NSString stringWithFormat:@"%@:%@", nocsd, egui],
      @"MOZ_DEFAULT_PREFS" : @"pref(\"widget.gtk.global-menu.enabled\", true);",
    };
    PASS_EQUAL(env, expected,
               "only what is installed is added, the header-bar preload first, gad before the "
               "user's theme");

    env = GWLaunchEnvironmentFor(@{ @"LD_PRELOAD" : @"/usr/lib/libmine.so " }, shipped, 0, NO,
                                 ^BOOL(NSString *path) {
                                   return NO;
                                 });
    PASS_EQUAL(env, (@{
                 @"LD_PRELOAD" : @"/usr/lib/libmine.so ",
                 @"MOZ_DEFAULT_PREFS" : @"pref(\"widget.gtk.global-menu.enabled\", true);"
               }),
               "on a system without the modules nothing is preloaded and nothing else is set");

    /* The loader takes spaces as well as colons between libraries. */
    env = GWLaunchEnvironmentFor(
        @{ @"LD_PRELOAD" : [NSString stringWithFormat:@"/usr/lib/libmine.so %@", egui] }, shipped,
        0, NO, exists);
    PASS_EQUAL([env objectForKey:@"LD_PRELOAD"],
               ([NSString stringWithFormat:@"%@:/usr/lib/libmine.so %@", nocsd, egui]),
               "a library already in a list separated by spaces is not added again");
    env = GWLaunchEnvironmentFor(
        @{ @"LD_PRELOAD" : [NSString stringWithFormat:@"%@::/usr/lib/libmine.so", nocsd] }, shipped,
        0, NO, exists);
    PASS_EQUAL([env objectForKey:@"LD_PRELOAD"],
               ([NSString stringWithFormat:@"%@:%@::/usr/lib/libmine.so", egui, nocsd]),
               "the caller's list is kept as it is, behind the added libraries");
    PASS_EQUAL(
        GWLaunchEnvironmentFor(@{ @"GTK_PATH" : @"/a /b" }, shipped, 0, NO, exists)[@"GTK_PATH"],
        ([NSString stringWithFormat:@"%@:/a /b", modules]),
        "a space only separates the items of LD_PRELOAD");

    /* A set-user-ID or set-group-ID program gets no preload: its loader
     * ignores the variable, and the old app's extra libraries have no
     * business in a program that runs with other rights. */
    env = GWLaunchEnvironmentFor(@{ @"LD_PRELOAD" : @"/usr/lib/libmine.so" }, shipped, 0, YES,
                                 exists);
    PASS_EQUAL([env objectForKey:@"LD_PRELOAD"], @"/usr/lib/libmine.so",
               "a set-ID program gets no library preloaded, the caller's own list stays");
    PASS_EQUAL([env objectForKey:@"GTK_MODULES"], @"gtk-appmenu-do",
               "but the module settings, which its toolkit checks itself");
    PASS_EQUAL(GWLaunchEnvironmentFor(@{}, shipped, 0, YES, exists)[@"LD_PRELOAD"], nil,
               "and none at all when the caller has none");

    PASS_EQUAL(GWLaunchEnvironment(@{}, @[ @{
                                     @"Lists" : @{ @"LD_PRELOAD" : @"/one.so" }
                                   } ],
                                   0),
               (@{ @"LD_PRELOAD" : @"/one.so" }), "the plain call looks at the real system");
    END_SET("the menu modules on a given system (S-SHELL-103, S-SHELL-125)")

    START_SET("set-ID programs (S-SHELL-125)")
    NSString *file = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"setid-%d", (int)getpid()]];
    [@"x" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    chmod([file fileSystemRepresentation], 0755);
    PASS(!GWProgramIsSetID(file), "a plain program is no set-ID program");
    chmod([file fileSystemRepresentation], 02755);
    PASS(GWProgramIsSetID(file), "set-group-ID counts");
    chmod([file fileSystemRepresentation], 04755);
    PASS(GWProgramIsSetID(file), "set-user-ID counts");
    [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
    PASS(!GWProgramIsSetID(file), "a file that is not there is none");
    END_SET("set-ID programs (S-SHELL-125)")

    START_SET("binary classification (S-SHELL-110 to S-SHELL-114)")
    NSString *what = nil;
    GWBinaryHost linuxX86 = Host(0, YES, 62);
    GWBinaryHost freebsdX86 = Host(9, NO, 62);
    PASS(GWClassifyExecutableHeader([@"#!/bin/sh\n" dataUsingEncoding:NSUTF8StringEncoding],
                                    linuxX86, &what) == GWBinaryKindOther,
         "a script is not ELF");
    PASS(GWClassifyExecutableHeader([NSData data], linuxX86, &what) == GWBinaryKindOther,
         "an empty file is not ELF");
    PASS(GWClassifyExecutableHeader([NSData dataWithBytes:"\x7f"
                                                          "EL"
                                                   length:3],
                                    linuxX86, &what) == GWBinaryKindOther,
         "a short file is not ELF");
    PASS(GWClassifyExecutableHeader(ElfHeader(2, 1, 0, 62, NO), linuxX86, &what) ==
             GWBinaryKindNative,
         "a plain ELF of the host's processor is native");
    PASS(GWClassifyExecutableHeader(ElfHeader(2, 1, 3, 62, NO), linuxX86, &what) ==
             GWBinaryKindNative,
         "a GNU ABI binary is native on Linux");
    PASS(GWClassifyExecutableHeader(ElfHeader(2, 1, 0, 62, NO), freebsdX86, &what) ==
             GWBinaryKindNative,
         "a plain ELF without a Linux note is native on FreeBSD");
    PASS(GWClassifyExecutableHeader(ElfHeader(2, 1, 9, 62, NO), freebsdX86, &what) ==
             GWBinaryKindNative,
         "a FreeBSD binary is native on FreeBSD");
    what = nil;
    PASS(GWClassifyExecutableHeader(ElfHeader(2, 1, 3, 62, NO), freebsdX86, &what) ==
             GWBinaryKindForeign,
         "a GNU ABI binary is foreign on FreeBSD");
    PASS([what isEqualToString:@"a Linux program"], "and says it is a Linux program");
    PASS(GWClassifyExecutableHeader(ElfHeader(2, 1, 0, 62, YES), freebsdX86, &what) ==
             GWBinaryKindForeign,
         "the Linux ABI tag note makes a plain ELF foreign on FreeBSD");
    PASS(GWClassifyExecutableHeader(ElfHeader(2, 1, 0, 62, YES), linuxX86, &what) ==
             GWBinaryKindNative,
         "the same note is native on Linux");
    PASS(GWClassifyExecutableHeader(ElfHeader(2, 1, 9, 62, NO), linuxX86, &what) ==
             GWBinaryKindForeign,
         "a FreeBSD binary is foreign on Linux");
    PASS([what isEqualToString:@"a FreeBSD program"], "named by its system");
    what = nil;
    PASS(GWClassifyExecutableHeader(ElfHeader(2, 1, 0, 183, NO), linuxX86, &what) ==
             GWBinaryKindForeign,
         "another processor is foreign");
    PASS([what isEqualToString:@"a program for the AArch64 processor"], "named by its processor");
    PASS(GWClassifyExecutableHeader(ElfHeader(1, 1, 0, 62, NO), linuxX86, &what) ==
             GWBinaryKindForeign,
         "another word size is foreign");
    PASS([what isEqualToString:@"a 32-bit program"], "named by its size");
    PASS(GWClassifyExecutableHeader(ElfHeader(2, 2, 0, 62, NO), linuxX86, &what) ==
             GWBinaryKindForeign,
         "another byte order is foreign");
    PASS(GWClassifyExecutableHeader(ElfHeader(2, 1, 0, 9999, NO), linuxX86, &what) ==
             GWBinaryKindForeign,
         "an unknown processor is foreign");
    PASS(GWClassifyExecutableHeader(ElfHeader(2, 1, 66, 62, NO), linuxX86, &what) ==
             GWBinaryKindForeign,
         "an unknown ABI is foreign");
    PASS(GWClassifyExecutableHeader(ElfHeader(0, 1, 0, 62, NO), linuxX86, &what) ==
             GWBinaryKindOther,
         "a damaged class is not taken as ELF");
    PASS(GWClassifyExecutableAtPath(@"/nonexistent-quokka", NULL) == GWBinaryKindOther,
         "an unreadable file counts as other");
    PASS(GWClassifyExecutableAtPath(@"/bin/sh", NULL) != GWBinaryKindForeign,
         "the shell of this system is not foreign");
    END_SET("binary classification (S-SHELL-110 to S-SHELL-114)")

    START_SET("out-of-memory score (S-SHELL-130)")
    NSString *file = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"t_oom-%d", (int)getpid()]];
    [@"-900\n" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    PASS(GWResetOOMScoreFile(file), "the score file is written");
    PASS([[[NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:NULL]
             stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
             isEqualToString:@"0"],
         "to the default score 0");
    [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
    PASS(!GWResetOOMScoreFile(@"/nonexistent-quokka/oom_score_adj"),
         "a missing file reports failure");
    PASS(GWResetOOMScore(2147483000), "a process that is gone counts as released");
    END_SET("out-of-memory score (S-SHELL-130)")

    START_SET("stderr tail (S-SHELL-121)")
    PASS(GWStderrTail([NSData data], 20, 4000) == nil, "nothing captured, no tail");
    PASS(GWStderrTail([@"\n\n  \n" dataUsingEncoding:NSUTF8StringEncoding], 20, 4000) == nil,
         "only blank lines, no tail");
    PASS([GWStderrTail([@"boom\n" dataUsingEncoding:NSUTF8StringEncoding], 20, 4000)
             isEqualToString:@"boom"],
         "a short text is whole");
    NSMutableString *many = [NSMutableString string];
    for (int i = 1; i <= 30; i++) {
      [many appendFormat:@"line %d\n", i];
    }
    NSString *tail = GWStderrTail([many dataUsingEncoding:NSUTF8StringEncoding], 3, 4000);
    PASS([tail isEqualToString:@"line 28\nline 29\nline 30"], "the last lines only");
    tail = GWStderrTail([many dataUsingEncoding:NSUTF8StringEncoding], 20, 20);
    PASS([tail isEqualToString:@"line 29\nline 30"], "the byte limit cuts at a line start");
    NSData *long1 = [@"x\nyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy\n" dataUsingEncoding:NSUTF8StringEncoding];
    tail = GWStderrTail(long1, 20, 10);
    PASS(tail != nil && [tail length] <= 10 && [tail hasPrefix:@"yyyy"],
         "a single line longer than the limit keeps its end");
    NSData *utf = [@"aaaa\u00e9\u00e9\u00e9" dataUsingEncoding:NSUTF8StringEncoding];
    tail = GWStderrTail(utf, 20, 5);
    PASS(tail != nil && [tail isEqualToString:@"\u00e9\u00e9"],
         "a cut never splits a UTF-8 sequence");
    NSData *bad = [NSData dataWithBytes:"ok\n\xff\xfe\n" length:6];
    PASS(GWStderrTail(bad, 20, 4000) != nil, "bytes that are not UTF-8 still give text");
    END_SET("stderr tail (S-SHELL-121)")

    START_SET("early exit decision (S-SHELL-120, S-SHELL-122)")
    PASS(GWLaunchFailureWanted(0.5, 1, NO), "a failure at once is shown");
    PASS(GWLaunchFailureWanted(9.9, 127, NO), "a failure just inside the watch is shown");
    PASS(!GWLaunchFailureWanted(10.0, 1, NO), "a failure after the watch is not shown");
    PASS(!GWLaunchFailureWanted(30, 1, NO), "a late failure is not shown");
    PASS(!GWLaunchFailureWanted(0.5, 0, NO), "success is not shown");
    PASS(GWLaunchFailureWanted(1, 11, YES), "a crash by signal is shown");
    PASS(GWLaunchFailureWanted(1, SIGABRT, YES), "an abort is a crash");
    PASS(GWLaunchFailureWanted(1, SIGILL, YES), "an illegal instruction is a crash");
    PASS(GWLaunchFailureWanted(1, SIGFPE, YES), "an arithmetic fault is a crash");
    PASS(GWLaunchFailureWanted(1, SIGBUS, YES), "a bus error is a crash");
    PASS(!GWLaunchFailureWanted(1, SIGKILL, YES), "being killed is a deliberate stop");
    PASS(!GWLaunchFailureWanted(1, SIGTERM, YES), "being terminated is a deliberate stop");
    PASS(!GWLaunchFailureWanted(1, SIGINT, YES), "an interrupt is a deliberate stop");
    PASS(!GWLaunchFailureWanted(1, SIGHUP, YES), "a hang-up is a deliberate stop");
    PASS(!GWLaunchFailureWanted(1, SIGQUIT, YES), "a quit signal is a deliberate stop");
    PASS(!GWLaunchFailureWanted(1, 0, YES), "signal number 0 is no crash");
    PASS(!GWLaunchFailureWanted(20, SIGSEGV, YES), "a late crash is not shown");
    PASS(GWLaunchWatchSeconds == 10.0, "the watch lasts ten seconds");
    END_SET("early exit decision (S-SHELL-120, S-SHELL-122)")

    START_SET("alert texts (S-SHELL-123, S-SHELL-114)")
    PASS([GWLaunchFailureTitle(@"Foo") rangeOfString:@"Foo"].location != NSNotFound,
         "the title of a refusal names the program");
    PASS([GWLaunchCrashTitle isEqualToString:@"Application Error"],
         "a program that failed gets the classic title");
    PASS_EQUAL(GWLaunchFailureMessage(@"Foo", 3, NO, @"bad thing"),
               @"The application \"Foo\" exited with status 3.\n\nbad thing",
               "an exit status is named, then the tail");
    PASS_EQUAL(GWLaunchFailureMessage(@"Foo", 11, YES, nil),
               @"The application \"Foo\" was ended by signal 11.\n\nIt printed no error message.",
               "a signal is named, with a placeholder when stderr was empty");
    NSString *f = GWForeignBinaryMessage(@"Foo", @"a Linux program");
    PASS([f rangeOfString:@"a Linux program"].location != NSNotFound &&
             [f rangeOfString:@"Foo"].location != NSNotFound,
         "the refusal says what the file is");
    END_SET("alert texts (S-SHELL-123, S-SHELL-114)")
  }
  return 0;
}
