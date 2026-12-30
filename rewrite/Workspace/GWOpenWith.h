/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Open With (S-PREF-401): the applications that open an item, the
 * per-file binding kept in the item's Finder metadata, the application of
 * a kind ("Change All..."), the notice other programs read when that
 * changes, the File > Open With submenu, Other... and the order in which
 * an item finds its application when it is opened. */

#import <AppKit/AppKit.h>

/* Distributed; user info "app" (name) and "exts" (array) (Core.md 4). */
extern NSString *const GWAppForExtensionDidChangeNotification;

/* How long a selection has to stay as it is before what only describes
 * it (the Open With menu, the preview pane) follows it (S-VIEW-436). */
extern const NSTimeInterval GWSelectionRest;

@interface GWOpenWith : NSObject

+ (GWOpenWith *)sharedOpenWith;

/* Keeps the submenu filled for what selection answers. */
- (void)attachToMenu:(NSMenu *)menu selection:(NSArray * (^)(void))selection;
/* The menu follows the selection once it has rested for GWSelectionRest:
 * while an arrow key repeats, nothing is looked up or built (S-VIEW-436).
 * YES while a change still waits. */
@property (nonatomic, readonly) BOOL refreshPending;
/* Listens for the notice of other programs (and our own). */
- (void)startListening;

/* The names of the applications that open path, the default first; def
 * receives the default's name (nil when there is none). */
+ (NSArray *)applicationsForPath:(NSString *)path defaultName:(NSString **)def;
/* The application bound to this one file, nil when there is none or it is
 * gone. */
+ (NSString *)boundApplicationOfPath:(NSString *)path;
/* Binds the file to the application (a path); NO with a reason. */
+ (BOOL)bindPath:(NSString *)path toApplication:(NSString *)application error:(NSString **)error;
/* "Change All...": every file with the extension of path opens in the
 * application (a name), and other programs are told. */
+ (void)changeAllLike:(NSString *)path toApplication:(NSString *)application;

/* Opens an item: its own binding, then the application of its kind or the
 * one the registry knows, then the user is asked. */
+ (BOOL)openPath:(NSString *)path;
/* YES when every path was opened. */
+ (BOOL)openPaths:(NSArray *)paths withApplication:(NSString *)application;
/* An application shown or launched: the list of applications is rebuilt,
 * one run at a time, when it is unknown or its Info.plist is newer. */
+ (void)noteApplication:(NSString *)path;
/* Other...: lets the user pick an application, after the current event. */
+ (void)chooseApplicationForPaths:(NSArray *)paths;

/* An "Open With" item with its submenu, for a context menu; nil when no
 * path is a document. */
+ (NSMenuItem *)menuItemForPaths:(NSArray *)paths;

@end

/* The "Open with" section of an Info window. */
@interface GWOpenWithSection : NSObject
- (instancetype)initWithPath:(NSString *)path;
/* Lays the section out in body (flipped) and answers its height. */
- (CGFloat)fillBody:(NSView *)body width:(CGFloat)width margin:(CGFloat)margin;
@end
