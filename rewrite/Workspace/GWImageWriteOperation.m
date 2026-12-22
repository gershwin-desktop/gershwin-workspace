/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWImageWriteOperation.h"
#import "GWOperationsProgress.h"
#import "GWOperationsQuestion.h"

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
  if (_writeState != ISOWriteStateWriting) {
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
  if (output.phase == GWImagePhaseWrite) {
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
    [task setArguments:GWImageWriteArguments(_helper, _image, _disk.device, _verify)];
    [task setStandardOutput:pipe];
    [task setStandardError:pipe];
    @try {
      [task launch];
    }
    @catch (NSException *exception) {
      [self performSelectorOnMainThread:@selector(finishWithStatus:)
                             withObject:@[ @(-1), [exception reason] ?: @"" ]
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
  /* Queued rather than run here: this is a main thread performer, which
   * can fire while the main thread waits for a Distributed Objects reply,
   * and a modal loop there holds that reply back. */
  switch (_writeState) {
    case ISOWriteStateCompleted:
      [GWOperationsQuestion
          tellTitle:@"Write Complete"
               text:[NSString stringWithFormat:@"\"%@\" was written to %@.  Its volumes appear "
                                               @"when the system has read the disk again.",
                                               name, [_disk title]]];
      break;
    case ISOWriteStateCancelled:
      [GWOperationsQuestion
          tellTitle:@"Write Stopped"
               text:[NSString stringWithFormat:@"Writing \"%@\" was stopped.  The disk may be "
                                               @"unusable until it is erased.",
                                               name]];
      break;
    default:
      [GWOperationsQuestion
          tellTitle:@"Write Failed"
               text:[NSString stringWithFormat:@"\"%@\" could not be written to %@: %@", name,
                                               [_disk title], _failure ?: @""]];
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

  [panel setTitle:@"Write Image to Disk"];
  [label setStringValue:[NSString stringWithFormat:@"Choose the disk to write \"%@\" to.", name]];
  [label setEditable:NO];
  [label setBezeled:NO];
  [label setDrawsBackground:NO];
  [content addSubview:label];
  for (GWDisk *disk in disks) {
    [popup addItemWithTitle:[disk title]];
  }
  [content addSubview:popup];
  [check setButtonType:NSSwitchButton];
  [check setTitle:@"Verify after writing"];
  [check setState:NSOnState];
  [content addSubview:check];
  [cancel setTitle:@"Cancel"];
  [cancel setKeyEquivalent:@"\e"];
  [cancel setTarget:NSApp];
  [cancel setAction:@selector(abortModal)];
  [content addSubview:cancel];
  [go setTitle:@"Continue"];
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
  NSAlert *alert;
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
    NSRunAlertPanel(@"No Disk Can Take the Image", @"No connected disk can take \"%@\".\n\n%@",
                    @"OK", nil, nil, name,
                    [refused length] > 0 ? refused : @"No disks were found.");
    return;
  }
  if (helper == nil || elevator == nil) {
    NSRunAlertPanel(@"Write Image to Disk", @"Writing images needs %@, which is not installed.",
                    @"OK", nil, nil,
                    helper == nil ? @"the helper gwimagewrite of Workspace" : @"sudo");
    return;
  }
  disk = [self chooseDiskFrom:usable forImage:name verify:&verify];
  if (disk == nil) {
    return;
  }
  volumeNames = [[disk.volumes valueForKey:@"name"] componentsJoinedByString:@"\", \""];
  alert = [[NSAlert alloc] init];
  [alert setAlertStyle:NSCriticalAlertStyle];
  [alert setMessageText:[NSString stringWithFormat:@"Erase \"%@\" and write \"%@\" to it?",
                                                   disk.model ?: disk.name, name]];
  [alert setInformativeText:
             [NSString stringWithFormat:@"Everything on the disk %@ will be erased%@.  This cannot "
                                        @"be undone.",
                                        [disk title],
                                        [disk.volumes count] > 0
                                            ? [NSString stringWithFormat:@", including the "
                                                                         @"volumes \"%@\"",
                                                                         volumeNames]
                                            : @""]];
  /* S-ISO-101: Return cancels. */
  [alert addButtonWithTitle:@"Cancel"];
  [alert addButtonWithTitle:@"Erase and Write"];
  if ([alert runModal] != NSAlertSecondButtonReturn) {
    return;
  }
  if (!GWUnmountDiskForWriting([GWVolumes systemVolumes], disk, &message)) {
    NSRunAlertPanel(@"Write Image to Disk", @"%@ Nothing was written.", @"OK", nil, nil,
                    message ?: @"A volume of the disk could not be unmounted.");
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
        tellTitle:@"Write Image to Disk"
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
        tellTitle:@"Write Image to Disk"
             text:[NSString stringWithFormat:@"\"%@\" cannot be written to %@: %@", name,
                                             [disk title], refusal]];
    return YES;
  }
  if (helper == nil || elevator == nil) {
    [GWOperationsQuestion
        tellTitle:@"Write Image to Disk"
             text:[NSString stringWithFormat:@"Writing images needs %@, which is not installed.",
                                             helper == nil ? @"the helper gwimagewrite of Workspace"
                                                           : @"sudo"]];
    return YES;
  }
  NSString *volumeNames = [[disk.volumes valueForKey:@"name"] componentsJoinedByString:@"\", \""];
  NSString *text = [NSString
      stringWithFormat:@"Everything on the disk %@ will be erased, including the volumes \"%@\".  "
                       @"This cannot be undone.",
                       [disk title], volumeNames];
  /* S-ISO-101: Return cancels. */
  [GWOperationsQuestion
         askTitle:[NSString stringWithFormat:@"Erase \"%@\" and write \"%@\" to it?",
                                             disk.model ?: disk.name, name]
             text:text
          buttons:@[ @"Cancel", @"Erase and Write" ]
      cancelIndex:0
       checkboxes:@[ @"Verify after writing" ]
           states:@[ @YES ]
            reply:^(NSUInteger index, NSArray *checked) {
              if (index != 1) {
                return;
              }
              NSString *message = nil;
              if (!GWUnmountDiskForWriting([GWVolumes systemVolumes], disk, &message)) {
                [GWOperationsQuestion
                    tellTitle:@"Write Image to Disk"
                         text:[NSString stringWithFormat:@"%@ Nothing was written.",
                                                         message
                                                             ?: @"A volume of the disk could "
                                                                @"not be unmounted."]];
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

@end
