/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Operations on items the user may not change (S-OPS-012 to S-OPS-014).
 * Before an operation starts, a bounded scan finds the first folder or item
 * the user may not change.  When the user authenticates, the whole operation
 * runs in a second process, the application's own binary started through
 * the elevation tool with its password prompt (sudo -A), which runs it with
 * this engine and no user interface.  Questions, progress and the end come
 * back over its pipes as GWPrivilegedChannel.h messages; the user's side
 * answers the questions with its own delegate, as for any operation.  The
 * elevation follows the sudo(8) manual; the processes follow the
 * execve(2), pipe(2) and poll(2) manuals. */

#import "GWOperation.h"
#import <Foundation/Foundation.h>

@class GWTrash;

/* What the user may not change for request: a folder that would get
 * entries, or the item that may not be taken out of its folder or renamed;
 * for a delete or a move across volumes every folder in the trees, to a
 * bounded depth and count.  nil when the user may do it all, and when the path is on a
 * read-only volume, where nobody could (S-OPS-012). */
NSString *GWPathNeedingAdministrator(GWOperationRequest *request, GWTrash *trash);

/* Whether path is on a volume mounted read-only, where nobody can change
 * anything. */
BOOL GWPathIsOnReadOnlyVolume(NSString *path);

/* Whether items can be put into folder: by the user, or by authenticating
 * as an administrator, which the operation asks for (S-OPS-012).  Reads the
 * disk: not for the main thread's frequent questions. */
BOOL GWFolderTakesItems(NSString *folder);

/* The flag that starts the application as the administrator side; defined
 * with the channel (GWPrivilegedChannel.h). */
extern const char *const GWFileOperationHelperFlag;

/* The elevation tool, or nil when none is installed. */
NSString *GWElevationToolPath(void);

/* The command that starts executable as the administrator side once
 * elevated: env(1) with the folders of the libraries this process loaded
 * as LD_LIBRARY_PATH, executable and the helper flag (S-OPS-012). */
NSArray *GWAdministratorSideCommand(NSString *executable);

/* The same for any other helper of executable, started with arguments
 * instead of the helper flag (the Inspector's lock helper, S-INSP-205). */
NSArray *GWAdministratorSideCommandWithArguments(NSString *executable, NSArray *arguments);

/* The command that runs executable as the administrator side: the
 * elevation tool, its password prompt option and the side command.  nil
 * when there is no route: no elevation tool, or the process is the
 * administrator already. */
NSArray *GWAdministratorCommand(NSString *executable);

/* The elevation tool with its password prompt and the side command with
 * arguments; nil as above. */
NSArray *GWAdministratorCommandWithArguments(NSString *executable, NSArray *arguments);

/* How an elevated command ended, by its exit status: done, refused by the
 * elevation tool (no password or a wrong one: its prompt has told the
 * user, so nothing more is said, S-OPS-013), or failed, which the user is
 * told, with what the command wrote when it wrote anything. */
typedef enum { GWElevatedEndDone, GWElevatedEndRefused, GWElevatedEndFailed } GWElevatedEnd;
GWElevatedEnd GWElevatedEndForExitStatus(int status);

/* The status an elevated helper ends with when it ran and failed, never
 * the one the elevation tool uses for a refusal. */
enum { GWElevatedHelperFailedStatus = 2 };

/* The administrator side, for an executable started with the helper flag:
 * reads one operation from standard input, runs it and reports on standard
 * output.  Paths and names are checked again here: folders absolute and
 * free of links, names one component.  The exit status. */
int GWAdministratorMain(void);

/* What the user's side of a run hears, on its worker thread. */
@protocol GWAdministratorRelay <NSObject>
- (BOOL)isStopped;
- (void)administratorReportedStatus:(NSDictionary *)status currentPath:(NSString *)path;
- (GWConflictChoice)administratorAsksConflict:(GWConflictType)type
                                       source:(NSString *)source
                                  destination:(NSString *)destination
                                   applyToAll:(BOOL *)all;
- (GWErrorChoice)administratorAsksAboutError:(NSError *)error;
@end

/* Keys of the end of a run. */
extern NSString *const GWAdministratorCompletedKey; /* arrays of from and to, "" for none */
extern NSString *const GWAdministratorSkippedKey;   /* paths */
extern NSString *const GWAdministratorRemovedKey;   /* removed source folders */
extern NSString *const GWAdministratorModesKey;     /* their permissions by path */
extern NSString *const GWAdministratorErrorKey;     /* NSError, when it failed */

/* Runs request on the calling worker thread through command and returns
 * its end, with the paths as the request named them.  nil and the reason
 * when the run was refused (no password) or the other side ended early
 * (S-OPS-013). */
NSDictionary *GWRunAsAdministrator(NSArray *command, GWOperationRequest *request,
                                   NSString *trashPath, id<GWAdministratorRelay> relay,
                                   NSError **failure);
