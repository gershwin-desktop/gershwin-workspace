/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Archives (Operations.md 1.8): which files are archives, the names
 * Compress and Extract give, the commands they run and how the tools'
 * words are read.  The work itself is an operation of the engine
 * (GWOperationKindCompress, GWOperationKindExtract), so it has a progress
 * row with Stop and its errors go through the operations' alerts.
 *
 * Only tools found on every supported system are run, chosen when the
 * operation runs: bsdtar (libarchive's tar; the BSDs' own on FreeBSD, the
 * libarchive package on OpenBSD) for archives, and gzip, bzip2, xz or zstd
 * for a single compressed file.  A missing tool is an error that names it;
 * nothing else is tried in its place. */

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, GWArchiveKind) {
  GWArchiveKindNone = 0,
  GWArchiveKindArchive,        /* holds items: zip, tar and its compressed forms, 7z, rar, ... */
  GWArchiveKindCompressedFile, /* one compressed file: "a.txt.gz" holds "a.txt" */
  GWArchiveKindClassic         /* StuffIt, Compact Pro, BinHex, MacBinary: unar expands them */
};

/* By the name alone, in either case; ".bin", ".sea" and unnamed classic
 * archives by what the file holds (GWClassicFile.h). */
GWArchiveKind GWArchiveKindOfPath(NSString *path);
/* Whether Extract is offered for path. */
BOOL GWIsArchivePath(NSString *path);

/* The name of what Extract makes: the archive's name without its archive
 * extensions ("a.tar.gz" and "a.tgz" give "a", "a.txt.gz" gives "a.txt"). */
NSString *GWArchiveFolderName(NSString *path);

/* The name Compress gives: "name.zip" for one item, "Archive.zip" for
 * several.  A name that starts with a dot keeps it ("._x" gives "._x.zip"). */
NSString *GWArchiveNameForItems(NSArray *names);

/* The first of name, "name 2", "name 3", ... that taken refuses.  For a
 * file the number goes before the last extension ("Archive 2.zip"); a
 * folder's whole name is kept ("a.b 2"). */
NSString *GWArchiveFreeName(NSString *name, BOOL isFolder, BOOL (^taken)(NSString *candidate));

/* Whether an archive member may be written: never an absolute path, a
 * ".." component or an empty name, which would land outside the folder
 * extracted into. */
BOOL GWArchiveMemberIsSafe(NSString *member);

/* The absolute path of the program name, searched in folders (nil: the
 * PATH of the process, then /usr/local/bin, /usr/bin and /bin); nil when
 * it is not installed. */
NSString *GWArchiveToolPath(NSString *name, NSArray *folders);

/* The command that runs tool, which may be the distribution's own build
 * of a program for another object runtime than the desktop's (unar): in
 * that case with the distribution's libraries before the desktop's, which
 * have the same names.  folders: where those libraries are looked for, nil
 * for the folders of /usr/lib. */
NSArray *GWArchiveDistributionCommand(NSString *tool, NSArray *arguments, NSArray *folders);

/* The tool of a single compressed file: "gzip", "bzip2", "xz" or "zstd";
 * nil for any other path. */
NSString *GWArchiveDecompressorName(NSString *path);

/* The arguments after the tool's path.  Compress reads the names, each
 * ended by a NUL, from its standard input, so no name is ever read as an
 * option, and adds each named item alone (the names list every item below
 * a folder); it adds the members of the archive metadata too, when not nil
 * (the "__MACOSX" companions, S-OPS-709), writes a zip archive to output
 * and names each item as it adds it.  List names every member with its size; Extract writes into
 * folder and names each member as it is done; Decompress writes the
 * file to its standard output. */
NSArray *GWArchiveCompressArguments(NSString *output, NSString *metadata);
NSArray *GWArchiveListArguments(NSString *archive);
NSArray *GWArchiveExtractArguments(NSString *archive, NSString *folder);
NSArray *GWArchiveDecompressArguments(NSString *path);

/* The member of a zip that carries the metadata of the item at relative
 * path: "__MACOSX/dir/._name" (S-OPS-709). */
NSString *GWArchiveCompanionMember(NSString *relative);

/* The environment the tools run in: the process's, with the C locale, so
 * what they write can be read. */
NSDictionary *GWArchiveToolEnvironment(void);

/* Reads what a tool wrote while it worked.  chunk is appended to pending,
 * which keeps an unfinished last line; every finished line that starts
 * with marker and a space ('a' while compressing, 'x' while extracting)
 * gives a member's name in the answer, other lines are added to errors. */
NSArray *GWArchiveTakeProgressLines(NSMutableString *pending, NSString *chunk, unichar marker,
                                    NSMutableString *errors);

/* One line of the listing: the member's name and its size.  NO for a line
 * that is no member. */
BOOL GWArchiveParseListLine(NSString *line, NSString **name, unsigned long long *size);

/* The reason, as the operation's alert says it, for what a tool wrote when
 * it failed. */
NSString *GWArchiveFailureReason(NSString *toolOutput);
