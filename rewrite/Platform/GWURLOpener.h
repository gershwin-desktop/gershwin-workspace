/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The pure parts of the URL opener (S-SHELL-300 to S-SHELL-318): where the
 * freedesktop files are, which handler the association files name for a URL
 * scheme, a strict read of a desktop entry and the command line its Exec
 * key makes for one URL.  Plain text files only: no GNOME, GLib or GTK
 * library and no xdg-open.  Nothing here starts a program (GWLauncher
 * does). */

#ifndef GW_URL_OPENER_H
#define GW_URL_OPENER_H

#import <Foundation/Foundation.h>

/* S-SHELL-301: the folders of the XDG base directory specification.
 * environment is a dictionary of variables (the process environment in
 * use); a missing, empty or relative variable takes its default. */
NSArray *GWXDGConfigDirectories(NSDictionary *environment); /* home first */
NSArray *GWXDGDataDirectories(NSDictionary *environment);   /* home first */

/* One desktop entry that passed the strict read (S-SHELL-310). */
@interface GWDesktopEntry : NSObject
@property (nonatomic, readonly, copy) NSString *desktopID;
@property (nonatomic, readonly, copy) NSString *filePath;
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly, copy) NSString *exec;
@property (nonatomic, readonly, copy) NSString *tryExec;     /* nil when absent */
@property (nonatomic, readonly, copy) NSString *icon;        /* nil when absent */
@property (nonatomic, readonly, copy) NSString *startupWMClass; /* nil when absent */
@property (nonatomic, readonly, copy) NSString *workingPath; /* Path key, nil when absent */
@property (nonatomic, readonly) BOOL terminal;

/* nil when the text is refused.  filePath and desktopID are what the field
 * code %k and the lookup use; they may be nil. */
+ (GWDesktopEntry *)entryWithText:(NSString *)text
                         filePath:(NSString *)filePath
                        desktopID:(NSString *)desktopID;
/* nil when the file cannot be read or is refused. */
+ (GWDesktopEntry *)entryAtPath:(NSString *)path desktopID:(NSString *)desktopID;

/* S-SHELL-313 to S-SHELL-316: the program and arguments that open url, with
 * every field code of Exec expanded; nil when the Exec line is refused or
 * cannot take this URL.  The program is not yet looked up. */
- (NSArray *)argumentsForURL:(NSString *)url;
@end

/* S-SHELL-140: the command of an entry started on its own: every file and
 * address code expands to nothing and the program is looked up on PATH of
 * environment (an absolute path as it is); nil when the line is refused or
 * the program is missing. */
NSArray *GWDesktopLaunchCommand(GWDesktopEntry *entry, NSDictionary *environment);

/* The picture file of an Icon value: an absolute path as it is, else the
 * icon of that name in the icon folders of the data directories; nil when
 * there is none. */
NSString *GWDesktopIconPath(NSString *icon, NSArray *directories);

/* S-SHELL-312: the words of an Exec value (already free of string escapes)
 * with url as the single document, or no document when url is nil. nil when
 * refused (an unquoted reserved character, an unclosed quote, a field code
 * inside quotes, an unknown field code, a first word that is a field code).
 * *takesURL says whether a code that carries the URL (%u, %U, %f, %F) was
 * found and used. */
NSArray *GWDesktopExecWords(NSString *exec, NSString *url, NSString *name, NSString *icon,
                            NSString *location, BOOL *takesURL);

/* S-SHELL-306: the value of a string key with the escapes \s \n \t \r \\
 * resolved; any other escape stays as written. */
NSString *GWDesktopUnescape(NSString *value);

/* S-SHELL-303: the lenient read of an association list (mimeapps.list or
 * mimeinfo.cache): a dictionary from group name to a dictionary from key to
 * an array of strings (the value split at unescaped semicolons, empty items
 * dropped).  Lines that are not a group, a comment or key=value are lost
 * alone. */
NSDictionary *GWParseAssociationList(NSString *text);

/* S-SHELL-304 and S-SHELL-305: the desktop file ids the association files
 * name for the scheme, best first, with removals applied and duplicates
 * dropped.  Not yet checked against the desktop entries. */
NSArray *GWURLSchemeCandidates(NSString *scheme, NSDictionary *environment);

/* S-SHELL-307: the entry of a desktop file id, searched in the applications
 * folder of each data directory, where "a-b.desktop" may also be
 * "a/b.desktop"; nil when none is valid. */
GWDesktopEntry *GWDesktopEntryForID(NSString *desktopID, NSDictionary *environment);

/* The handler S-SHELL-308 picks for an absolute URL string: the first
 * candidate of its scheme whose entry is valid, can take the URL and whose
 * program exists.  *argv is the command with the absolute program path in
 * place; nil when there is no handler. */
GWDesktopEntry *GWURLHandlerForURL(NSString *url, NSDictionary *environment, NSArray **argv);

/* S-SHELL-318: the alert for an address nothing handles. */
NSString *GWNoURLHandlerTitle(NSString *scheme);
NSString *GWNoURLHandlerMessage(NSString *url);

#endif
