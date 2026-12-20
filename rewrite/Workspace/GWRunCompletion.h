/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What Tools > Run... decides about its line, free of windows so it is
 * tested without a display (S-DESK-048): the words, what they name and
 * what to offer as completion. */

#import <Foundation/Foundation.h>

/* The words of a command line; nil for an empty line or an open quote. */
NSArray *GWRunCommandWords(NSString *line);

/* The executable a command word names: a path as it is, a bare name
 * looked up in the directories of PATH; nil when there is none. */
NSString *GWRunCommandExecutable(NSString *word);

/* How long a directory listing is reused (Q-C-0002), in seconds. */
extern const NSTimeInterval GWListingCacheLifetime;

/* The sorted names in directories, each listed at most once per lifetime
 * so typing does not rescan on every key.  Sorting makes the first match
 * the same on every file system (Q-C-0004). */
@interface GWListingCache : NSObject
/* The clock answers seconds from any fixed start; tests move it. */
- (instancetype)initWithClock:(NSTimeInterval (^)(void))clock;
- (NSArray *)namesInDirectory:(NSString *)path;
@end

/* The rest of the typed line to show in grey, or nil.  A word with a
 * slash or a leading tilde completes like Go to Folder.  Otherwise the
 * whole line is a command name, completed from the names of the
 * application folders (a bundle without ".app"); the PATH folders are
 * searched only when explicitTab is YES (Q-C-0003, Q-C-0005). */
NSString *GWRunCompletionSuffix(NSString *typed, BOOL explicitTab, NSArray *applicationFolders,
                                NSArray *pathFolders, GWListingCache *cache);

/* The folders of the PATH variable. */
NSArray *GWRunPathFolders(void);

/* The standard application folders, in the order they are searched. */
NSArray *GWRunApplicationFolders(void);

typedef NS_ENUM(NSInteger, GWRunTargetKind) {
  GWRunTargetExecutable,
  GWRunTargetApplication,
  GWRunTargetURL
};

/* What a line starts: a program, an application bundle, or a URL. */
@interface GWRunTarget : NSObject
@property (nonatomic) GWRunTargetKind kind;
/* The executable or bundle path, or the URL text. */
@property (nonatomic, copy) NSString *location;
@property (nonatomic, copy) NSArray *arguments;
@end

/* The target of a line, nil when it names none.  A URL needs no file to
 * exist (Q-C-0011).  When the first word does not resolve, the longest
 * run of words joined by spaces that does is the program and the rest
 * are arguments, for names typed without quotes (Q-C-0012). */
GWRunTarget *GWRunTargetForLine(NSString *line, NSArray *applicationFolders);
