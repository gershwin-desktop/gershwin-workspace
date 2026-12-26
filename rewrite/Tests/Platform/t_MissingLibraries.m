/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A program that cannot start for want of a library: the loader's
 * messages, the queries for the providing package and the request
 * PackageManager gets (S-SHELL-126 to S-SHELL-128). */

#import "GWMissingLibraries.h"
#import "Testing.h"

static NSArray *Missing(NSString *output)
{
  return GWMissingLibrariesInLoaderOutput(output);
}

int main(void)
{
  @autoreleasepool {
    START_SET("loader messages (S-SHELL-126)")
    PASS_EQUAL(Missing(@"/tmp/needy: error while loading shared libraries: libwtpgone.so.1: "
                       @"cannot open shared object file: No such file or directory\n"),
               @[ @"libwtpgone.so.1" ], "glibc names the missing library");
    PASS_EQUAL(Missing(@"Error loading shared library libSDL-1.2.so.0: No such file or "
                       @"directory (needed by /tmp/needy)\n"
                       @"Error loading shared library libz.so.1: No such file or directory "
                       @"(needed by /tmp/needy)\n"
                       @"Error relocating /tmp/needy: wtp_gone: symbol not found\n"),
               (@[ @"libSDL-1.2.so.0", @"libz.so.1" ]), "musl names every missing library");
    PASS_EQUAL(Missing(@"ld-elf.so.1: Shared object \"libwtpgone.so.1\" not found, required by "
                       @"\"needy\"\n"),
               @[ @"libwtpgone.so.1" ], "the FreeBSD loader names the missing library");
    PASS_EQUAL(Missing(@"ld.so: needy: can't load library 'libwtpgone.so.1.0'\n"),
               @[ @"libwtpgone.so.1.0" ], "the OpenBSD loader names the missing library");
    PASS_EQUAL(Missing(@"some output first\n"
                       @"./a: error while loading shared libraries: liba.so.2: cannot open "
                       @"shared object file: No such file or directory\n"
                       @"./b: error while loading shared libraries: liba.so.2: cannot open "
                       @"shared object file: No such file or directory\n"
                       @"ld-elf.so.1: Shared object \"libb.so.3\" not found, required by "
                       @"\"liba.so.2\"\n"),
               (@[ @"liba.so.2", @"libb.so.3" ]), "several libraries, each once, in order");
    PASS_EQUAL(Missing(@"./needy: error while loading shared libraries: libfoo.so.1: wrong ELF "
                       @"class: ELFCLASS32\n"),
               @[], "a library of the wrong kind is not missing");
    PASS_EQUAL(Missing(@"./needy: symbol lookup error: ./needy: undefined symbol: wtp_gone\n"), @[],
               "a missing symbol is not a missing library");
    PASS_EQUAL(Missing(@"Error loading shared library libfoo.so.1: Exec format error (needed by "
                       @"./needy)\n"),
               @[], "musl's unusable library is not missing");
    PASS_EQUAL(Missing(@"ld-elf.so.1: /tmp/needy: Undefined symbol \"wtp_gone\"\n"), @[],
               "the FreeBSD loader's missing symbol is not a missing library");
    PASS_EQUAL(Missing(@"Segmentation fault\nboom happened\n"), @[],
               "an ordinary failure names no library");
    PASS_EQUAL(Missing(@"error while loading shared libraries: : cannot open shared object file"),
               @[], "an empty name is no library");
    PASS_EQUAL(Missing(nil), @[], "no output names no library");
    END_SET("loader messages (S-SHELL-126)")

    START_SET("the providing package (S-SHELL-127)")
    PASS_EQUAL(GWProviderQuery(@"libSDL-1.2.so.0", GWPackageSystemDebian),
               (@[ @"apt-file", @"search", @"-l", @"-x", @"/libSDL-1\\.2\\.so\\.0$" ]),
               "Debian asks apt-file for the exact file name");
    PASS_EQUAL(GWProviderQuery(@"libSDL-1.2.so.0", GWPackageSystemArch),
               (@[ @"pacman", @"-Fq", @"libSDL-1.2.so.0" ]), "Arch asks pacman's file database");
    PASS_EQUAL(GWProviderQuery(@"libwtpgone.so.1", GWPackageSystemFreeBSD),
               (@[ @"pkg", @"provides", @"/libwtpgone\\.so\\.1$" ]), "FreeBSD asks pkg provides");
    PASS_EQUAL(GWProviderQuery(@"libSDL.so.8.0", GWPackageSystemOpenBSD),
               (@[ @"pkg_locate", @"/libSDL.so.8." ]),
               "OpenBSD asks pkg_locate for any minor version of the library");
    PASS(GWProviderQuery(@"libwtpgone.so.1", GWPackageSystemNone) == nil,
         "a system without a query has none");
    PASS(GWProviderQuery(@"../x", GWPackageSystemDebian) == nil &&
             GWProviderQuery(@"-x", GWPackageSystemArch) == nil &&
             GWProviderQuery(@"", GWPackageSystemArch) == nil,
         "a name that is no library file is never asked for");

    PASS_EQUAL(GWProgramProviderQuery(@"smbnetfs", GWPackageSystemDebian),
               (@[ @"apt-file", @"search", @"-l", @"-x", @"/s?bin/smbnetfs$" ]),
               "a program is looked for in the bin and sbin folders (S-SHELL-129)");
    PASS_EQUAL(GWProgramProviderQuery(@"7z", GWPackageSystemArch),
               (@[ @"pacman", @"-Fq", @"/usr/bin/7z" ]), "Arch asks for the program's path");
    PASS_EQUAL(GWProgramProviderQuery(@"fuse.iso", GWPackageSystemFreeBSD),
               (@[ @"pkg", @"provides", @"/s?bin/fuse\\.iso$" ]),
               "FreeBSD asks for the exact name");
    PASS_EQUAL(GWProgramProviderQuery(@"sshfs", GWPackageSystemOpenBSD),
               (@[ @"pkg_locate", @"/bin/sshfs" ]), "OpenBSD asks pkg_locate");
    PASS(GWProgramProviderQuery(@"a/b", GWPackageSystemDebian) == nil &&
             GWProgramProviderQuery(@"-x", GWPackageSystemDebian) == nil &&
             GWProgramProviderQuery(@"sshfs", GWPackageSystemNone) == nil,
         "no query for a path, an option or a system without one");

    PASS_EQUAL(GWProvidersInQueryOutput(@"libsdl1.2debian\nlibsdl1.2-compat\nlibsdl1.2debian\n",
                                        GWPackageSystemDebian),
               (@[ @"libsdl1.2debian", @"libsdl1.2-compat" ]), "apt-file's package names");
    PASS_EQUAL(GWProvidersInQueryOutput(@"extra/sdl12-compat\nmultilib/lib32-sdl12-compat\n",
                                        GWPackageSystemArch),
               (@[ @"sdl12-compat", @"lib32-sdl12-compat" ]),
               "pacman's names without the repository");
    PASS_EQUAL(GWProvidersInQueryOutput(@"Name    : sdl12-1.2.15_1\n"
                                        @"Comment : Cross-platform multimedia library\n"
                                        @"Repo    : FreeBSD\n"
                                        @"Filename: usr/local/lib/libSDL-1.2.so.0\n"
                                        @"\n"
                                        @"Name    : py311-foo-bar-2.0\n",
                                        GWPackageSystemFreeBSD),
               (@[ @"sdl12", @"py311-foo-bar" ]), "pkg provides's names without the version");
    PASS_EQUAL(GWProvidersInQueryOutput(@"sdl-1.2.15p20:devel/sdl:/usr/local/lib/libSDL.so.8.0\n"
                                        @"gtk+3-cups-3.24.41:x11/gtk+3,-cups:/usr/local/lib/"
                                        @"libgtk-3.so.2201.0\n",
                                        GWPackageSystemOpenBSD),
               (@[ @"sdl", @"gtk+3-cups" ]), "pkg_locate's package stems");
    PASS_EQUAL(GWProvidersInQueryOutput(@"E: The cache is empty\n", GWPackageSystemDebian), @[],
               "an error message names no package");
    PASS_EQUAL(GWProvidersInQueryOutput(nil, GWPackageSystemArch), @[], "no output, no package");
    END_SET("the providing package (S-SHELL-127)")

    START_SET("the request PackageManager gets (S-SHELL-128)")
    NSDictionary *request = GWPackageRequest(nil, @[ @"libsdl1.2debian" ]);
    NSDictionary *found = @{@"packages" : @[ @"libsdl1.2debian" ]};
    PASS_EQUAL(request, found, "a program without a bundle asks for the packages found");
    NSDictionary *bundle = @{
      @"packages" : @[ @"util-linux" ],
      @"os_overrides" : @{ @"freebsd" : @{ @"packages" : @[] } }
    };
    request = GWPackageRequest(bundle, @[ @"libsdl1.2debian", @"util-linux" ]);
    PASS_EQUAL([request objectForKey:@"os_overrides"], [bundle objectForKey:@"os_overrides"],
               "the bundle's own entries per system are kept");
    PASS_EQUAL([request objectForKey:@"packages"], (@[ @"util-linux", @"libsdl1.2debian" ]),
               "the packages found are added to the bundle's, each once");
    PASS_EQUAL(GWPackagesOfRequest(request), (@[ @"util-linux", @"libsdl1.2debian" ]),
               "the alert names the request's packages");
    PASS_EQUAL(GWPackagesOfRequest(GWPackageRequest(nil, @[])), @[],
               "nothing found, nothing to install");
    PASS_EQUAL(GWPackagesOfRequest(@{ @"packages" : @"not a list" }), @[],
               "a malformed list is no package");
    PASS_EQUAL(GWPackageRequestPath(@"/tmp/requests", @"Sdl"), @"/tmp/requests/Sdl.plist",
               "the request is named after the program");
    PASS_EQUAL(GWPackageRequestPath(@"/tmp/requests", @"a/b"), @"/tmp/requests/a_b.plist",
               "a name never leaves the folder");
    PASS_EQUAL(GWApplicationBundleOfProgram(@"/tmp/ml/Sdl.app/Sdl"), @"/tmp/ml/Sdl.app",
               "the bundle of an application's program");
    PASS_EQUAL(GWApplicationBundleOfProgram(@"/tmp/ml/Sdl.app/x86_64/linux/Sdl"),
               @"/tmp/ml/Sdl.app", "also from a folder inside the bundle");
    PASS(GWApplicationBundleOfProgram(@"/usr/bin/needy") == nil, "a plain program has none");
    END_SET("the request PackageManager gets (S-SHELL-128)")
  }
  return 0;
}
