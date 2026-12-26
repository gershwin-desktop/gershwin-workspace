/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWImageWriteOperation.h"
#import "GWAlert.h"
#import "GWLibraryOffer.h"
#import "GWLocalization.h"
#import "GWOperationsProgress.h"
#import "GWOperationsQuestion.h"

#import <GWCoreServices/GWMissingProgram.h>
#import <GWCoreServices/GWTaskLaunch.h>
#import <GWPlatform/ISOWriteState.h>

#include <errno.h>
#include <poll.h>
#include <unistd.h>

/* The engine's own initializer (Core/GWOperationPrivate.h): the row and
 * the counters the progress window reads come from GWOperation. */
@interface GWOperation (GWImageWriteInit)
- (instancetype)initWithRequest:(GWOperationRequest *)request
                     identifier:(NSUInteger)identifier
                          queue:(GWOperationQueue *)queue
                          trash:(GWTrash *)trash;
@end

/* How much of the bar the verification takes. */
static const double VerifyShare = 0.05;

@implementation GWImageWriteOperation {
  NSString *_image;
  /* Format Disk (S-ISO-505): the FAT name; nil for an image write. */
  NSString *_label;
  GWDisk *_disk;
  BOOL _verify;
  NSString *_helper;
  NSString *_elevator;
  unsigned long long _imageSize;

  /* Changed on the main thread only (S-ISO-302). */
  ISOWriteState _writeState;
  NSString *_failure;

  /* Shared with the reading thread. */
  NSCondition *_lock;
  BOOL _stopAsked;
  unsigned long long _written;
  unsigned long long _verified;
  double _progress;
  BOOL _updatePending;
}

- (instancetype)initWithImage:(NSString *)image
                         disk:(GWDisk *)disk
                       verify:(BOOL)verify
                       helper:(NSString *)helper
                     elevator:(NSString *)elevator
{
  GWOperationRequest *request =
      [GWOperationRequest requestWithKind:GWOperationKindCopy
                                   source:[image stringByDeletingLastPathComponent]
                              destination:disk.device
                                    names:@[ [image lastPathComponent] ]];
  self = [super initWithRequest:request identifier:0 queue:nil trash:nil];
  if (self != nil) {
    _image = [image copy];
    _disk = disk;
    _verify = verify;
    _helper = [helper copy];
    _elevator = [elevator copy];
    _imageSize = [[[NSFileManager defaultManager] attributesOfItemAtPath:image
                                                                   error:NULL] fileSize];
    _lock = [[NSCondition alloc] init];
    _writeState = ISOWriteStateIdle;
  }
  return self;
}

- (instancetype)initErasingDisk:(GWDisk *)disk
                         volume:(NSString *)mountPoint
                           name:(NSString *)name
                         helper:(NSString *)helper
                       elevator:(NSString *)elevator
{
  /* The row's icon is the volume's (S-OPS-905). */
  GWOperationRequest *request =
      [GWOperationRequest requestWithKind:GWOperationKindCopy
                                   source:[mountPoint stringByDeletingLastPathComponent]
                              destination:disk.device
                                    names:@[ [mountPoint lastPathComponent] ]];
  self = [super initWithRequest:request identifier:0 queue:nil trash:nil];
  if (self != nil) {
    _label = GWDiskFATName(name);
    _disk = disk;
    _helper = [helper copy];
    _elevator = [elevator copy];
    _lock = [[NSCondition alloc] init];
    _writeState = ISOWriteStateIdle;
  }
  return self;
}

- (NSString *)progressTitle
{
  if (_label != nil) {
    return [NSString stringWithFormat:GWLocalized(@"Erasing \"%@\"", @"progress: disk"),
                                      _disk.model ?: _disk.name];
  }
  return nil;
}

- (BOOL)canStop
{
  /* Halfway through, a disk would have no file system at all. */
  return _label == nil;
}

/* Main thread only, see ISOWriteState.h. */
- (void)takeEvent:(ISOWriteEvent)event
{
  _writeState = ISOWriteStateAfterEvent(_writeState, event);
}

#pragma mark What the progress row reads (S-OPS-905)

- (GWOperationState)state
{
  if (ISOWriteStateIsFinished(_writeState)) {
    return _writeState == ISOWriteStateFailed ? GWOperationStateFailed : GWOperationStateDone;
  }
  return _writeState == ISOWriteStateIdle ? GWOperationStatePending : GWOperationStateRunning;
}

- (GWOperationStage)stage
{
  switch (_writeState) {
    case ISOWriteStateWriting:
    case ISOWriteStateVerifying:
      return GWOperationStageRunning;
    case ISOWriteStateCompleted:
    case ISOWriteStateFailed:
    case ISOWriteStateCancelled:
      return GWOperationStageComplete;
    default:
      return GWOperationStagePreflighting;
  }
}

- (BOOL)isStopped
{
  [_lock lock];
  BOOL stopped = _stopAsked;
  [_lock unlock];
  return stopped;
}

- (BOOL)needsConfirmation
{
  return NO;
}

- (NSString *)currentPath
{
  return _image;
}

- (NSDictionary *)status
{
  [_lock lock];
  unsigned long long written = MIN(_written, _imageSize);
  double progress = _progress;
  [_lock unlock];
  return @{
    GWOperationTotalBytesKey : @(_imageSize),
    GWOperationBytesCompleteKey : @(written),
    GWOperationBytesRemainingKey : @(_imageSize - written),
    GWOperationTotalObjectsKey : @1,
    GWOperationObjectsCompleteKey : @0,
    GWOperationObjectsRemainingKey : @1,
    GWOperationTotalUserVisibleObjectsKey : @1,
    GWOperationUserVisibleObjectsCompleteKey : @0,
    GWOperationUserVisibleObjectsRemainingKey : @1,
    GWOperationThroughputKey : @0,
    GWOperationProgressKey : @(progress)
  };
}

- (void)stop
{
  /* S-ISO-402: verification is never stopped halfway; a Stop after the
   * image is written comes too late (S-ISO-302). */
  if (_writeState != ISOWriteStateWriting || ![self canStop]) {
    return;
  }
  [_lock lock];
  _stopAsked = YES;
  [_lock unlock];
}

#pragma mark Running

- (void)begin
{
  [self takeEvent:ISOWriteEventValidate];
  [self takeEvent:ISOWriteEventConfirm];
  [self takeEvent:ISOWriteEventUnmount];
  [self takeEvent:ISOWriteEventWrite];
  [[GWOperationsProgress sharedProgress] addOperation:self];
  [NSThread detachNewThreadSelector:@selector(runHelper) toTarget:self withObject:nil];
}

- (void)noteLine:(NSString *)line output:(GWImageHelperOutput *)output
{
  if (![output takeLine:line]) {
    return;
  }
  [_lock lock];
  if (_label != nil) {
    _progress = MAX(_progress, (double)output.done / (double)MAX(1ULL, output.total));
  }
  else if (output.phase == GWImagePhaseWrite) {
    _written = output.done;
    _progress =
        MAX(_progress, (1 - VerifyShare) * (double)output.done / (double)MAX(1ULL, _imageSize));
  }
  else {
    _written = _imageSize;
    _verified = output.done;
    _progress = MAX(_progress, (1 - VerifyShare) + VerifyShare * (double)output.done /
                                                       (double)MAX(1ULL, output.total));
  }
  BOOL post = !_updatePending;
  _updatePending = YES;
  [_lock unlock];
  if (post) {
    [self performSelectorOnMainThread:@selector(deliverUpdate)
                           withObject:nil
                        waitUntilDone:NO
                                modes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
  }
}

- (void)deliverUpdate
{
  [_lock lock];
  _updatePending = NO;
  BOOL verifying = _verified > 0;
  [_lock unlock];
  if (verifying && _writeState == ISOWriteStateWriting) {
    [self takeEvent:ISOWriteEventVerify];
  }
  [[GWOperationsProgress sharedProgress] updateOperation:self];
}

- (void)runHelper
{
  @autoreleasepool {
    GWImageHelperOutput *output = [[GWImageHelperOutput alloc] init];
    NSTask *task = [[NSTask alloc] init];
    NSPipe *pipe = [NSPipe pipe];
    NSMutableData *pending = [NSMutableData data];
    int fd = [[pipe fileHandleForReading] fileDescriptor];
    BOOL stopSent = NO;
    int status;

    [task setLaunchPath:_elevator];
    [task setArguments:_label != nil
                           ? GWDiskEraseArguments(_helper, _disk.device, _label)
                           : GWImageWriteArguments(_helper, _image, _disk.device, _verify)];
    [task setStandardOutput:pipe];
    [task setStandardError:pipe];
    /* This thread ends with the write, maybe before the helper is
     * collected (S-OPS-708). */
    NSString *reason = nil;
    if (!GWLaunchTask(task, &reason)) {
      [self performSelectorOnMainThread:@selector(finishWithStatus:)
                             withObject:@[ @(-1), reason ?: @"" ]
                          waitUntilDone:NO];
      return;
    }
    /* S-ISO-304: a short poll, so Stop does not wait for the next line. */
    for (;;) {
      struct pollfd ready = { fd, POLLIN, 0 };
      int n = poll(&ready, 1, 100);
      if (n < 0 && errno == EINTR) {
        continue;
      }
      if (!stopSent && self.isStopped) {
        /* S-ISO-303: the elevation tool passes the signal on; a helper left
         * running would go on writing as root. */
        stopSent = YES;
        [task terminate];
      }
      if (n > 0) {
        char buffer[4096];
        ssize_t got = read(fd, buffer, sizeof(buffer));
        if (got <= 0) {
          break;
        }
        [pending appendBytes:buffer length:(NSUInteger)got];
        for (;;) {
          const char *bytes = [pending bytes];
          const char *newline = memchr(bytes, '\n', [pending length]);
          if (newline == NULL) {
            break;
          }
          NSUInteger length = (NSUInteger)(newline - bytes);
          NSString *line = [[NSString alloc] initWithBytes:bytes
                                                    length:length
                                                  encoding:NSUTF8StringEncoding];
          [pending replaceBytesInRange:NSMakeRange(0, length + 1) withBytes:NULL length:0];
          if (line != nil) {
            [self noteLine:line output:output];
          }
        }
      }
    }
    if ([pending length] > 0) {
      NSString *line = [[NSString alloc] initWithData:pending encoding:NSUTF8StringEncoding];
      [self noteLine:line ?: @"" output:output];
    }
    [task waitUntilExit];
    status = [task terminationStatus];
    [self performSelectorOnMainThread:@selector(finishWithStatus:)
                           withObject:@[ @(status), [output errorForStatus:status] ?: @"" ]
                        waitUntilDone:NO];
  }
}

- (void)finishWithStatus:(NSArray *)result
{
  int status = [[result firstObject] intValue];
  NSString *reason = [result lastObject];
  NSString *name = [_image lastPathComponent];

  /* S-ISO-203: done only when the helper exited with 0, whatever Stop
   * asked meanwhile (S-ISO-302). */
  if (status == 0) {
    [self takeEvent:ISOWriteEventSucceed];
  }
  else if (self.isStopped) {
    [self takeEvent:ISOWriteEventStopped];
  }
  else {
    _failure = reason;
    [self takeEvent:ISOWriteEventFail];
  }
  /* The row goes first, so the alert is not shown over a busy row. */
  [[GWOperationsProgress sharedProgress] removeOperation:self];
  if (_label != nil) {
    /* S-ISO-505: one alert, as for an image. */
    if (_writeState == ISOWriteStateCompleted) {
      [GWOperationsQuestion
          tellTitle:GWLocalized(@"Format Complete", @"alert title")
               text:[NSString stringWithFormat:GWLocalized(@"%@ was formatted as FAT32 named "
                                                           @"\"%@\".",
                                                           @"alert: disk, name"),
                                               [_disk title], _label]];
    }
    else {
      [GWOperationsQuestion
          tellTitle:GWLocalized(@"Format Failed", @"alert title")
               text:[reason length] > 0 ? reason : GWLocalized(@"Formatting failed.", @"alert")];
    }
    return;
  }
  /* Queued rather than run here: this is a main thread performer, which
   * can fire while the main thread waits for a Distributed Objects reply,
   * and a modal loop there holds that reply back. */
  switch (_writeState) {
    case ISOWriteStateCompleted:
      [GWOperationsQuestion
          tellTitle:GWLocalized(@"Write Complete", @"alert title")
               text:[NSString stringWithFormat:GWLocalized(
                                                   @"\"%@\" was written to %@.  Its volumes appear "
                                                   @"when the system has read the disk again.",
                                                   @"alert: image, disk"),
                                               name, [_disk title]]];
      break;
    case ISOWriteStateCancelled:
      [GWOperationsQuestion
          tellTitle:GWLocalized(@"Write Stopped", @"alert title")
               text:[NSString stringWithFormat:GWLocalized(
                                                   @"Writing \"%@\" was stopped.  The disk may be "
                                                   @"unusable until it is erased.",
                                                   @"alert"),
                                               name]];
      break;
    default:
      [GWOperationsQuestion
          tellTitle:GWLocalized(@"Write Failed", @"alert title")
               text:[NSString stringWithFormat:GWLocalized(@"\"%@\" could not be written to %@: %@",
                                                           @"alert: image, disk, reason"),
                                               name, [_disk title], _failure ?: @""]];
      break;
  }
}

@end

#pragma mark The dialogue

@implementation GWImageWriter

+ (BOOL)canWritePaths:(NSArray *)paths
{
  return [paths count] == 1 && GWIsDiskImagePath([paths firstObject]);
}

/* S-ISO-101: the disk and whether to verify; nil when cancelled. */
+ (GWDisk *)chooseDiskFrom:(NSArray *)disks forImage:(NSString *)name verify:(BOOL *)verify
{
  NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 440, 150)
                                              styleMask:NSTitledWindowMask
                                                backing:NSBackingStoreBuffered
                                                  defer:YES];
  NSView *content = [panel contentView];
  NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 104, 400, 34)];
  NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(20, 74, 400, 24)
                                                    pullsDown:NO];
  NSButton *check = [[NSButton alloc] initWithFrame:NSMakeRect(20, 48, 400, 20)];
  NSButton *cancel = [[NSButton alloc] initWithFrame:NSMakeRect(232, 12, 90, 26)];
  NSButton *go = [[NSButton alloc] initWithFrame:NSMakeRect(330, 12, 90, 26)];
  NSInteger answer;

  [panel setTitle:GWLocalized(@"Write Image to Disk", @"window and alert title")];
  [label
      setStringValue:[NSString stringWithFormat:GWLocalized(@"Choose the disk to write \"%@\" to.",
                                                            @"write image panel"),
                                                name]];
  [label setEditable:NO];
  [label setBezeled:NO];
  [label setDrawsBackground:NO];
  [content addSubview:label];
  for (GWDisk *disk in disks) {
    [popup addItemWithTitle:[disk title]];
  }
  [content addSubview:popup];
  [check setButtonType:NSSwitchButton];
  [check setTitle:GWLocalized(@"Verify after writing", @"checkbox")];
  [check setState:NSOnState];
  [content addSubview:check];
  [cancel setTitle:GWLocalized(@"Cancel", @"button")];
  [cancel setKeyEquivalent:@"\e"];
  [cancel setTarget:NSApp];
  [cancel setAction:@selector(abortModal)];
  [content addSubview:cancel];
  [go setTitle:GWLocalized(@"Continue", @"button")];
  [go setKeyEquivalent:@"\r"];
  [go setTarget:NSApp];
  [go setAction:@selector(stopModal)];
  [content addSubview:go];
  [panel center];
  answer = [NSApp runModalForWindow:panel];
  [panel orderOut:nil];
  if (answer != NSModalResponseStop) {
    return nil;
  }
  *verify = [check state] == NSOnState;
  return [disks objectAtIndex:(NSUInteger)[popup indexOfSelectedItem]];
}

/* What is said when the helper or sudo is missing; sudo is a package of
 * the system, so it is offered (S-SHELL-129); the helper is Workspace's
 * own. */
+ (NSString *)missingHelperText:(NSString *)helper
{
  NSString *format =
      GWLocalized(@"Writing images needs %@, which is not installed.", @"alert: program");
  if (helper == nil) {
    return [NSString stringWithFormat:format, @"the helper gwimagewrite of Workspace"];
  }
  return GWMissingProgramMessage(@"sudo", format);
}

+ (void)writeImageAtPath:(NSString *)path
{
  NSString *name = [path lastPathComponent];
  unsigned long long size = [[[NSFileManager defaultManager] attributesOfItemAtPath:path
                                                                              error:NULL] fileSize];
  NSArray *disks = [[[GWDiskScanner alloc] initWithSystem:GWCurrentSystem()] disks];
  NSMutableArray *usable = [NSMutableArray array];
  NSMutableString *refused = [NSMutableString string];
  NSString *helper = [[NSBundle mainBundle] pathForResource:@"gwimagewrite" ofType:nil];
  NSString *elevator = GWElevationToolPath(); /* (T-036) shared lookup */
  NSString *volumeNames, *message = nil;
  GWDisk *disk;
  BOOL verify = YES;

  if (![self canWritePaths:@[ path ]]) {
    return;
  }
  for (GWDisk *each in disks) {
    NSString *why = [each refusalForImageSize:size];
    if (why == nil) {
      [usable addObject:each];
    }
    else {
      [refused appendFormat:@"%@: %@\n", [each title], why];
    }
  }
  if ([usable count] == 0) {
    /* S-ISO-004: one alert, every disk and why. */
    GWShowAlert(GWLocalized(@"No Disk Can Take the Image", @"alert title"),
                [NSString stringWithFormat:GWLocalized(@"No connected disk can take \"%@\".\n\n%@",
                                                       @"alert: image, reasons"),
                                           name,
                                           [refused length] > 0
                                               ? refused
                                               : GWLocalized(@"No disks were found.", @"alert")]);
    return;
  }
  if (helper == nil || elevator == nil) {
    /* sudo is offered for installation (S-SHELL-129). */
    NSString *title = GWLocalized(@"Write Image to Disk", @"window and alert title");
    NSString *text = [self missingHelperText:helper];
    if (!GWOfferMissingProgram(title, text)) {
      GWShowAlert(title, text);
    }
    return;
  }
  disk = [self chooseDiskFrom:usable forImage:name verify:&verify];
  if (disk == nil) {
    return;
  }
  volumeNames = [[disk.volumes valueForKey:@"name"] componentsJoinedByString:@"\", \""];
  NSString *question =
      [NSString stringWithFormat:GWLocalized(@"Erase \"%@\" and write \"%@\" to it?",
                                             @"question: disk, image"),
                                 disk.model ?: disk.name, name];
  NSString *consequence =
      [disk.volumes count] > 0
          ? [NSString
                stringWithFormat:GWLocalized(@"Everything on the disk %@ will be erased, including "
                                             @"the volumes \"%@\".  This cannot be undone.",
                                             @"question: disk, volumes"),
                                 [disk title], volumeNames]
          : [NSString
                stringWithFormat:GWLocalized(@"Everything on the disk %@ will be erased.  This "
                                             @"cannot be undone.",
                                             @"question: disk"),
                                 [disk title]];
  /* S-ISO-101: Return cancels; the caution sign, as erasing cannot be undone. */
  if (GWRunAlertWithPicture(
          question, consequence,
          @[ GWLocalized(@"Cancel", @"button"), GWLocalized(@"Erase and Write", @"button") ], 0,
          [NSImage imageNamed:@"NSCaution"]) != 1) {
    return;
  }
  if (!GWUnmountDiskForWriting([GWVolumes systemVolumes], disk, &message)) {
    GWShowAlert(
        GWLocalized(@"Write Image to Disk", @"window and alert title"),
        [NSString stringWithFormat:GWLocalized(@"%@ Nothing was written.", @"alert: reason"),
                                   message
                                       ?: GWLocalized(@"A volume of the disk could not "
                                                      @"be unmounted.",
                                                      @"alert")]);
    return;
  }
  [[[GWImageWriteOperation alloc] initWithImage:path
                                           disk:disk
                                         verify:verify
                                         helper:helper
                                       elevator:elevator] begin];
}

+ (BOOL)writeDroppedPaths:(NSArray *)paths ontoVolume:(NSString *)mountPoint
{
  if (![self canWritePaths:paths]) {
    return NO;
  }
  NSString *path = [paths firstObject];
  NSArray *disks = [[[GWDiskScanner alloc] initWithSystem:GWCurrentSystem()] disks];
  GWDisk *disk = GWDiskWithVolumeAt(disks, mountPoint);
  NSString *name = [path lastPathComponent];
  if (disk == nil) {
    /* A volume that takes files gets the ordinary copy; one that does not
     * says why nothing happens (S-ISO-005). */
    if ([[NSFileManager defaultManager] isWritableFileAtPath:mountPoint]) {
      return NO;
    }
    [GWOperationsQuestion
        tellTitle:GWLocalized(@"Write Image to Disk", @"window and alert title")
             text:[NSString stringWithFormat:@"\"%@\" cannot be written to \"%@\": the volume "
                                             @"is not on a disk that an image can be written to, "
                                             @"and it cannot take files.",
                                             name, [mountPoint lastPathComponent]]];
    return YES;
  }
  unsigned long long size = [[[NSFileManager defaultManager] attributesOfItemAtPath:path
                                                                              error:NULL] fileSize];
  NSString *helper = [[NSBundle mainBundle] pathForResource:@"gwimagewrite" ofType:nil];
  NSString *elevator = GWElevationToolPath();
  /* Q-C-0193: a refused drop says why.  Panels are queued: the drop runs
   * from the run loop, after the drag. */
  NSString *refusal = [disk refusalForImageSize:size];
  if (refusal != nil) {
    [GWOperationsQuestion
        tellTitle:GWLocalized(@"Write Image to Disk", @"window and alert title")
             text:[NSString stringWithFormat:@"\"%@\" cannot be written to %@: %@", name,
                                             [disk title], refusal]];
    return YES;
  }
  if (helper == nil || elevator == nil) {
    [GWOperationsQuestion tellTitle:GWLocalized(@"Write Image to Disk", @"window and alert title")
                               text:[self missingHelperText:helper]];
    return YES;
  }
  NSString *volumeNames = [[disk.volumes valueForKey:@"name"] componentsJoinedByString:@"\", \""];
  NSString *text = [NSString
      stringWithFormat:
          GWLocalized(@"Everything on the disk %@ will be erased, including the volumes \"%@\".  "
                      @"This cannot be undone.",
                      @"question: disk, volumes"),
          [disk title], volumeNames];
  /* S-ISO-101: Return cancels. */
  [GWOperationsQuestion
         askTitle:[NSString stringWithFormat:GWLocalized(@"Erase \"%@\" and write \"%@\" to it?",
                                                         @"question: disk, image"),
                                             disk.model ?: disk.name, name]
             text:text
          buttons:@[ GWLocalized(@"Cancel", @"button"), GWLocalized(@"Erase and Write", @"button") ]
      cancelIndex:0
       checkboxes:@[ GWLocalized(@"Verify after writing", @"checkbox") ]
           states:@[ @YES ]
            reply:^(NSUInteger index, NSArray *checked) {
              if (index != 1) {
                return;
              }
              NSString *message = nil;
              if (!GWUnmountDiskForWriting([GWVolumes systemVolumes], disk, &message)) {
                [GWOperationsQuestion
                    tellTitle:GWLocalized(@"Write Image to Disk", @"window and alert title")
                         text:[NSString
                                  stringWithFormat:GWLocalized(@"%@ Nothing was written.",
                                                               @"alert: reason"),
                                                   message
                                                       ?: GWLocalized(@"A volume of the disk could "
                                                                      @"not be unmounted.",
                                                                      @"alert")]];
                return;
              }
              [[[GWImageWriteOperation alloc] initWithImage:path
                                                       disk:disk
                                                     verify:[[checked firstObject] boolValue]
                                                     helper:helper
                                                   elevator:elevator] begin];
            }];
  return YES;
}

+ (void)formatVolume:(GWVolume *)volume volumes:(GWVolumes *)volumes
{
  NSString *title = GWLocalized(@"Format Disk", @"alert title");
  NSString *helper = [[NSBundle mainBundle] pathForResource:@"gwimagewrite" ofType:nil];
  NSString *elevator = GWElevationToolPath();
  GWDiskScanner *scanner = [[GWDiskScanner alloc] initWithSystem:GWCurrentSystem()];
  GWDisk *disk;
  NSString *refusal;
  NSMutableString *list = [NSMutableString string];

  if (!GWVolumeCanBeFormatted(volume)) {
    return;
  }
  scanner.includesLoopDevices = YES;
  disk = GWDiskWithVolumeAt([scanner disks], volume.mountPoint);
  refusal = disk != nil ? [disk refusalForFormatting]
                        : GWLocalized(@"It is not on a disk that can be erased.", @"alert");
  /* Panels are queued: this runs from a menu, maybe inside a Distributed
   * Objects call. */
  if (refusal != nil) {
    [GWOperationsQuestion
        tellTitle:title
             text:[NSString stringWithFormat:GWLocalized(@"\"%@\" cannot be formatted.  %@",
                                                         @"alert: volume, reason"),
                                             volume.name, refusal]];
    return;
  }
  if (helper == nil || elevator == nil) {
    /* sudo is offered for installation (S-SHELL-129); the helper is
     * Workspace's own. */
    NSString *format =
        GWLocalized(@"Formatting needs %@, which is not installed.", @"alert: program");
    [GWOperationsQuestion
        tellTitle:title
             text:helper == nil ? [NSString stringWithFormat:format, @"gwimagewrite"]
                                : GWMissingProgramMessage(@"sudo", format)];
    return;
  }
  for (GWVolume *each in disk.volumes) {
    [list appendFormat:GWLocalized(@"- \"%@\" (%@) at %@\n", @"alert: volume, device, folder"),
                       each.name, each.device, each.mountPoint];
  }
  /* S-ISO-502: Cancel is the default, so Return keeps the disk. */
  [GWOperationsQuestion
      confirmTitle:[NSString stringWithFormat:GWLocalized(@"Format \"%@\"?", @"question: disk"),
                                              disk.model ?: volume.name]
              text:[NSString
                       stringWithFormat:GWLocalized(@"Erases all data on %@ and formats it as "
                                                    @"FAT32 named \"%@\".\n\nDevice: %@%@\n\n"
                                                    @"Volumes:\n%@\nThis cannot be undone.",
                                                    @"question: disk, name, device, removable, "
                                                    @"volumes"),
                                        [disk title], GWDiskFATName(volume.name), disk.device,
                                        disk.removable ? GWLocalized(@", removable", @"device")
                                                       : @"",
                                        list]
           buttons:@[ GWLocalized(@"Cancel", @"button"), GWLocalized(@"Format", @"button") ]
       cancelIndex:0
             reply:^(NSUInteger index) {
               NSString *message = nil;
               if (index != 1) {
                 return;
               }
               if (!GWUnmountDiskForWriting(volumes, disk, &message)) {
                 [GWOperationsQuestion
                     tellTitle:title
                          text:[NSString stringWithFormat:GWLocalized(@"%@ Nothing was erased.",
                                                                      @"alert: reason"),
                                                          message ?: @""]];
                 return;
               }
               [[[GWImageWriteOperation alloc] initErasingDisk:disk
                                                        volume:volume.mountPoint
                                                          name:volume.name
                                                        helper:helper
                                                      elevator:elevator] begin];
             }];
}

@end
