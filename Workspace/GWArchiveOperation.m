/* GWArchiveOperation.m
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWArchiveOperation.h"
#import "AppearanceMetrics.h"
#import "FSNode.h"
#import "FSNodeRep.h"
#import "GWProgressEstimate.h"

/* The row repaints at this rate at most; libarchive reports every block. */
static const NSTimeInterval GWArchiveReportInterval = 0.1;

@interface GWArchiveOperation (Private)
- (id)initCompressing:(BOOL)compress paths:(NSArray *)paths output:(NSString *)outputPath;
- (void)start;
- (NSImage *)icon;
- (void)runWorker:(id)unused;
- (void)showProgress:(NSArray *)doneAndTotal;
- (void)workerFinished:(NSNumber *)ok;
@end

@implementation GWArchiveOperation

+ (void)compressPaths:(NSArray *)paths toArchive:(NSString *)outputPath
{
  GWArchiveOperation *op = [[self alloc] initCompressing:YES paths:paths output:outputPath];

  [op start];
  RELEASE(op);
}

+ (void)extractArchive:(NSString *)archivePath toDirectory:(NSString *)destDir
{
  GWArchiveOperation *op = [[self alloc] initCompressing:NO
                                                   paths:[NSArray arrayWithObject:archivePath]
                                                  output:destDir];

  [op start];
  RELEASE(op);
}

+ (NSString *)archivePathForPaths:(NSArray *)paths
{
  NSString *first = [paths objectAtIndex:0];
  NSString *folder = [first stringByDeletingLastPathComponent];
  NSString *base = NSLocalizedString(@"Archive", @"Name of an archive of several items");
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *path;
  NSUInteger number = 1;

  if ([paths count] == 1) {
    base = [[first lastPathComponent] stringByDeletingPathExtension];
    if ([base length] == 0) {
      /* A dot file has only an extension. */
      base = [first lastPathComponent];
    }
  }
  path = [folder stringByAppendingPathComponent:[base stringByAppendingPathExtension:@"zip"]];
  while ([fm fileExistsAtPath:path]) {
    number++;
    path = [folder stringByAppendingPathComponent:[[NSString stringWithFormat:@"%@ %lu", base,
                                                                              (unsigned long)number]
                                                      stringByAppendingPathExtension:@"zip"]];
  }
  return path;
}

+ (NSString *)titleForCompressing:(BOOL)compress paths:(NSArray *)paths
{
  if ([paths count] != 1) {
    return [NSString stringWithFormat:NSLocalizedString(@"Compressing %lu items", @""),
                                      (unsigned long)[paths count]];
  }
  return [NSString stringWithFormat:(compress ? NSLocalizedString(@"Compressing “%@”", @"")
                                              : NSLocalizedString(@"Expanding “%@”", @"")),
                                    [[paths objectAtIndex:0] lastPathComponent]];
}

- (void)dealloc
{
  RELEASE(_paths);
  RELEASE(_outputPath);
  RELEASE(_estimate);
  RELEASE(_error);
  [super dealloc];
}

/* The archiving thread's progress: hand it to the main thread now and
 * then, and say whether the user has asked to stop. */
- (BOOL)archiveDidProcessBytes:(unsigned long long)done ofTotal:(unsigned long long)total
{
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];

  if ((now - _lastReport) >= GWArchiveReportInterval || done >= total) {
    _lastReport = now;
    [self
        performSelectorOnMainThread:@selector(showProgress:)
                         withObject:[NSArray
                                        arrayWithObjects:[NSNumber numberWithUnsignedLongLong:done],
                                                         [NSNumber
                                                             numberWithUnsignedLongLong:total],
                                                         nil]
                      waitUntilDone:NO];
  }
  return __atomic_load_n(&_stopped, __ATOMIC_RELAXED) == 0;
}

- (void)progressRowDidRequestStop:(GWProgressRow *)row
{
  __atomic_store_n(&_stopped, 1, __ATOMIC_RELAXED);
  [row setStopEnabled:NO];
  [row setStatus:NSLocalizedString(@"Stopping...", @"")];
}

@end

@implementation GWArchiveOperation (Private)

- (id)initCompressing:(BOOL)compress paths:(NSArray *)paths output:(NSString *)outputPath
{
  self = [super init];
  if (self != nil) {
    _compress = compress;
    ASSIGN(_paths, paths);
    ASSIGN(_outputPath, outputPath);
  }
  return self;
}

- (void)start
{
  _row = [[GWProgressPanel sharedPanel] addRowWithDelegate:self];
  [_row setIcon:[self icon]];
  [_row setTitle:[[self class] titleForCompressing:_compress paths:_paths]];
  [_row setStatus:NSLocalizedString(@"Preparing...", @"")];
  [_row setIndeterminate:YES];

  /* A GNUstep thread, not libdispatch: a GCD worker running Objective-C
   * can race the main thread's +load and crash. The thread keeps the
   * operation alive until it has finished. */
  [NSThread detachNewThreadSelector:@selector(runWorker:) toTarget:self withObject:nil];
}

- (NSImage *)icon
{
  FSNodeRep *rep = [FSNodeRep sharedInstance];

  if ([_paths count] != 1) {
    return [rep multipleSelectionIconOfSize:(int)METRICS_PROGRESS_ICON_SIDE];
  }
  return [rep iconOfSize:(int)METRICS_PROGRESS_ICON_SIDE
                 forNode:[FSNode nodeWithPath:[_paths objectAtIndex:0]]];
}

- (void)runWorker:(id)unused
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSError *error = nil;
  BOOL ok;

  if (_compress) {
    ok = [GWMetaArchive compressPaths:_paths toArchiveAt:_outputPath progress:self error:&error];
  }
  else {
    ok = [GWMetaArchive extractArchive:[_paths objectAtIndex:0]
                                 toDir:_outputPath
                              progress:self
                                 error:&error];
  }
  if (!ok) {
    ASSIGN(_error, error);
  }
  [self performSelectorOnMainThread:@selector(workerFinished:)
                         withObject:[NSNumber numberWithBool:ok]
                      waitUntilDone:YES];
  [pool release];
}

- (void)showProgress:(NSArray *)doneAndTotal
{
  double done = [[doneAndTotal objectAtIndex:0] doubleValue];
  double total = [[doneAndTotal objectAtIndex:1] doubleValue];
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];

  if (_row == nil || total <= 0.0) {
    return;
  }
  if (_estimate == nil) {
    _estimate = [[GWProgressEstimate alloc] initWithTotal:total startTime:now];
    [_row setIndeterminate:NO];
    [_row setMaxValue:total];
  }
  [_estimate setDone:done atTime:now];
  [_row setDoubleValue:[_estimate done]];
  if (__atomic_load_n(&_stopped, __ATOMIC_RELAXED) == 0) {
    [_row setStatus:[GWProgressEstimate descriptionOfBytes:[_estimate done]
                                                   ofTotal:total
                                          secondsRemaining:[_estimate secondsRemaining]]];
  }
}

- (void)workerFinished:(NSNumber *)ok
{
  [[GWProgressPanel sharedPanel] removeRow:_row];
  _row = nil;

  if ([ok boolValue]) {
    return;
  }
  /* Half an archive or half a folder is of no use to anyone. */
  [[NSFileManager defaultManager] removeFileAtPath:_outputPath handler:nil];

  if ([[_error domain] isEqual:NSCocoaErrorDomain] && [_error code] == NSUserCancelledError) {
    return;
  }
  /* Not from here: this runs as a main thread performer, also while the
   * main thread waits for the reply of a Distributed Objects call, and an
   * alert's modal loop there holds back that reply and every request
   * behind it until the alert is closed.  A timer in the default mode
   * fires outside that pass, as the launcher's error alerts do. */
  [self performSelector:@selector(reportFailure)
             withObject:nil
             afterDelay:0.0
                inModes:[NSArray arrayWithObject:NSDefaultRunLoopMode]];
}

- (void)reportFailure
{
  /* The title of an alert panel is not a format, only its message is. */
  NSString *name = [_compress ? _outputPath : [_paths objectAtIndex:0] lastPathComponent];
  NSString *format = _compress ? NSLocalizedString(@"“%@” could not be created.", @"")
                               : NSLocalizedString(@"“%@” could not be expanded.", @"");
  NSRunAlertPanel([NSString stringWithFormat:format, name], @"%@", NSLocalizedString(@"OK", @""),
                  nil, nil, [_error localizedDescription]);
}

@end
