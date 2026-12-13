/* GWArchiveOperation.h
 *
 * Compresses items into a zip archive or expands an archive into a
 * folder on a thread of its own, shown as a row of the shared progress
 * window like any other file operation.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <AppKit/AppKit.h>

#import "GWMetaArchive.h"
#import "GWProgressPanel.h"

@class GWProgressEstimate;

@interface GWArchiveOperation : NSObject <GWProgressRowDelegate, GWMetaArchiveProgress> {
  BOOL _compress;
  NSArray *_paths;
  NSString *_outputPath;
  GWProgressRow *_row;
  GWProgressEstimate *_estimate;
  /* Written on the main thread, read on the archiving thread. */
  int _stopped;
  /* Only touched on the archiving thread. */
  NSTimeInterval _lastReport;
  NSError *_error;
}

/* Both return at once; the output appears when the work is done. A
 * stopped or failed operation removes what it had written, so outputPath
 * and destDir must not exist yet. */
+ (void)compressPaths:(NSArray *)paths toArchive:(NSString *)outputPath;

+ (void)extractArchive:(NSString *)archivePath toDirectory:(NSString *)destDir;

/* Where Compress puts the archive of paths: beside them, named after the
 * one item or "Archive" for several, numbered from 2 when that is taken. */
+ (NSString *)archivePathForPaths:(NSArray *)paths;

/* The sentence the progress row shows for the operation. */
+ (NSString *)titleForCompressing:(BOOL)compress paths:(NSArray *)paths;

@end
