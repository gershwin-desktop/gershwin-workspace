/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Location files (S-CORE-092): what a link dropped on a folder becomes.
 * The file is a property list with the key URL, written with tab indents,
 * and it carries Finder information and a classic fork with the link as
 * a url resource, so older Finders show and open it too. */

#import <Foundation/Foundation.h>

@interface GWLocationFile : NSObject

/* The file name for a link: the link without its scheme and the slashes
 * after it, every further slash as a colon, and an extension after the
 * protocol (.webloc for the web, .ftploc for ftp...).  nil for a relative
 * link or one that leaves no name. */
+ (NSString *)fileNameForURL:(NSString *)url;

/* Writes the location file for url into folder under a free name and
 * answers its path; nil with error set when the link is refused or the
 * file cannot be written. */
+ (NSString *)writeLocationForURL:(NSString *)url
                         inFolder:(NSString *)folder
                            error:(NSString **)error;

/* The property list text of a location file. */
+ (NSData *)contentsForURL:(NSString *)url;

/* The absolute link a location file holds (S-CORE-093): the URL key of a
 * property list in any of its forms, the URL line of the InternetShortcut
 * group of a .url file, or, for a file whose data holds neither, the url
 * resource an older Finder kept in the classic fork.  nil for anything
 * else. */
+ (NSString *)linkInContents:(NSData *)contents resourceFork:(NSData *)fork;

/* The same for the file at path; only files named as location files are
 * read, so opening any other file costs nothing. */
+ (NSString *)linkOfFileAtPath:(NSString *)path;

@end
