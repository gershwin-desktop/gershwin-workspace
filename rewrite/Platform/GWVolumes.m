/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The differ, the watcher and the unmount, eject and rename routes of
 * the volume pipeline, written from the umount(8), fusermount(1),
 * eject(1), camcontrol(8), sudo(8) and poll(2) and kqueue(2) manuals. */

#import <GWCoreServices/GWTaskLaunch.h>

#import "GWFileSystemTools.h"
#import "GWLocalization.h"
#import "GWVolumes.h"

#import <AppKit/NSApplication.h> /* the modal run loop modes */

#include <errno.h>
#include <fcntl.h>
#include <unistd.h>

#if defined(__linux__)
#include <poll.h>
#elif defined(__FreeBSD__) || defined(__NetBSD__) || defined(__DragonFly__)
#include <poll.h>
#include <sys/event.h>
#include <sys/time.h>
#include <sys/types.h>
#elif !defined(_WIN32)
#include <poll.h>
#endif

@interface GWVolume (GWVolumesPrivate)
- (void)setName:(NSString *)name;
@end

#pragma mark Differ

@implementation GWVolumeChanges

- (instancetype)initWithAppeared:(NSArray *)appeared
                     disappeared:(NSArray *)disappeared
                         changed:(NSArray *)changed
{
  self = [super init];
  if (self != nil) {
    _appeared = appeared;
    _disappeared = disappeared;
    _changed = changed;
  }
  return self;
}

+ (GWVolumeChanges *)changesFrom:(NSArray *)before to:(NSArray *)after
{
  NSMutableDictionary *old = [NSMutableDictionary dictionary];
  NSMutableArray *appeared = [NSMutableArray array];
  NSMutableArray *changed = [NSMutableArray array];
  NSMutableArray *disappeared = [NSMutableArray array];
  NSMutableSet *seen = [NSMutableSet set];

  for (GWVolume *volume in before) {
    [old setObject:volume forKey:[volume mountPoint]];
  }
  for (GWVolume *volume in after) {
    GWVolume *previous = [old objectForKey:[volume mountPoint]];
    [seen addObject:[volume mountPoint]];
    if (previous == nil) {
      [appeared addObject:volume];
    }
    else if (![previous isEqual:volume]) {
      [changed addObject:volume];
    }
  }
  for (GWVolume *volume in before) {
    if (![seen containsObject:[volume mountPoint]]) {
      [disappeared addObject:volume];
    }
  }
  return [[GWVolumeChanges alloc] initWithAppeared:appeared
                                       disappeared:disappeared
                                           changed:changed];
}

- (BOOL)isEmpty
{
  return [_appeared count] == 0 && [_disappeared count] == 0 && [_changed count] == 0;
}

@end

#pragma mark Announced unmounts (S-DESK-043)

NSString *const GWUnmountAnnouncementFile = @"/tmp/.gw-umount-flag";

NSArray *GWAnnouncedMountPoints(NSArray *announced, NSArray *volumes)
{
  NSMutableArray *result = [NSMutableArray array];
  NSSet *names = [NSSet setWithArray:announced];

  for (GWVolume *volume in volumes) {
    if ([names containsObject:[volume mountPoint]] || [names containsObject:[volume device]] ||
        [names containsObject:[volume wholeDisk]]) {
      [result addObject:[volume mountPoint]];
    }
  }
  return result;
}

/* The announced paths and when they were written.  The file stays: the
 * desktop and other watchers each need it, and whichever woke first would
 * otherwise eat it.  The tools empty a stale one themselves. */
static NSArray *readAnnouncements(NSString *file, NSDate **when)
{
  NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:file
                                                                              error:NULL];
  NSString *text = [NSString stringWithContentsOfFile:file
                                             encoding:NSUTF8StringEncoding
                                                error:NULL];
  NSMutableArray *paths = [NSMutableArray array];

  if (text == nil) {
    return paths;
  }
  *when = [attributes fileModificationDate] ?: [NSDate date];
  for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
    if ([line hasPrefix:@"/"]) {
      [paths addObject:line];
    }
  }
  return paths;
}

#pragma mark Removal record (S-PLAT-608)

static const NSTimeInterval expectedRemovalLifetime = 30.0;

@implementation GWRemovalRecord {
  NSMutableDictionary *_expected; /* path -> date of the unmount */
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _expected = [NSMutableDictionary dictionary];
  }
  return self;
}

- (void)noteUserUnmountOfPath:(NSString *)path at:(NSDate *)when
{
  [_expected setObject:when forKey:path];
}

- (void)noteUnmountFailedForPath:(NSString *)path
{
  [_expected removeObjectForKey:path];
}

- (void)noteMountOfPath:(NSString *)path
{
  [_expected removeObjectForKey:path];
}

- (BOOL)takeExpectedRemovalOfPath:(NSString *)path at:(NSDate *)when
{
  NSDate *noted = [_expected objectForKey:path];

  if (noted == nil) {
    return NO;
  }
  [_expected removeObjectForKey:path];
  return [when timeIntervalSinceDate:noted] <= expectedRemovalLifetime;
}

@end

#pragma mark Volumes

static int runTool(NSString *tool, NSArray *arguments, NSString **output)
{
  NSTask *task = [[NSTask alloc] init];
  NSPipe *pipe = [NSPipe pipe];
  NSData *data;

  [task setLaunchPath:tool];
  [task setArguments:arguments];
  [task setStandardOutput:pipe];
  [task setStandardError:pipe];
  /* Unmounting runs on worker threads that may end first (S-OPS-708). */
  if (!GWLaunchTask(task, output)) {
    return -1;
  }
  data = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  if (output != NULL) {
    *output = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
  }
  return [task terminationStatus];
}

static NSString *systemTool(NSString *name)
{
  /* Only the system's own directories: a tool run as root must not be
   * found through a search path someone else can write to. */
  NSArray *directories =
      @[ @"/sbin", @"/bin", @"/usr/sbin", @"/usr/bin", @"/usr/local/sbin", @"/usr/local/bin" ];
  NSFileManager *manager = [NSFileManager defaultManager];

  for (NSString *directory in directories) {
    NSString *path = [directory stringByAppendingPathComponent:name];
    if ([manager isExecutableFileAtPath:path]) {
      return path;
    }
  }
  return nil;
}

NSString *GWEjectFailureText(GWUnmountStatus status, NSString *message)
{
  NSString *output = [message lowercaseString] ?: @"";
  if (status == GWUnmountBusy) {
    return GWLocalized(@"It is in use. Close the files and programs that use it, then try again.",
                       @"why a volume cannot be ejected");
  }
  if (status == GWUnmountRefused) {
    return message;
  }
  if ([output rangeOfString:@"no password was provided"].location != NSNotFound) {
    return nil;
  }
  if ([output rangeOfString:@"password"].location != NSNotFound) {
    return GWLocalized(@"The administrator password was not accepted.",
                       @"why a volume cannot be ejected");
  }
  return GWLocalized(@"The system could not unmount it.", @"why a volume cannot be ejected");
}

@implementation GWVolumes {
  GWSystem _system;
  GWVolumeClassifier *_classifier;
  NSMutableDictionary *_pendingNames; /* mount point -> name until the table changes */
  void (^_handler)(GWVolumeChanges *, NSArray *);
  NSArray *_lastVolumes;
  NSArray *_lastAnnouncement; /* paths and date, on the watcher */
  int _stopPipe[2];
  NSCondition *_watcherDone;
  BOOL _watcherRunning;
  BOOL _watching;
}

- (instancetype)initWithSystem:(GWSystem)system classifier:(GWVolumeClassifier *)classifier
{
  self = [super init];
  if (self != nil) {
    _system = system;
    _classifier = classifier;
    _removals = [[GWRemovalRecord alloc] init];
#if !defined(_WIN32)
    _announcementFile = GWUnmountAnnouncementFile;
#endif
    _pendingNames = [NSMutableDictionary dictionary];
    _lastVolumes = @[];
    _stopPipe[0] = _stopPipe[1] = -1;
    _watcherDone = [[NSCondition alloc] init];
    _runner = ^int(NSString *tool, NSArray *arguments, NSString **output) {
      return runTool(tool, arguments, output);
    };
    _toolLocator = ^NSString *(NSString *name) {
      return systemTool(name);
    };
    _tableReader = ^NSArray *(void) {
      return [GWMountEntry currentEntries];
    };
  }
  return self;
}

+ (GWVolumes *)systemVolumes
{
  GWSystem system = GWCurrentSystem();
  GWVolumeClassifier *classifier =
      [[GWVolumeClassifier alloc] initWithSystem:system
                                            user:NSUserName()
                                labelDirectories:GWLabelDirectories(system)];

  return [[GWVolumes alloc] initWithSystem:system classifier:classifier];
}

- (void)dealloc
{
  [self stopWatching];
}

- (NSArray *)readVolumes
{
  NSArray *volumes;

  @synchronized(_classifier) {
    volumes = [_classifier volumesFromEntries:_tableReader()];
  }
  @synchronized(_pendingNames) {
    for (GWVolume *volume in volumes) {
      NSString *pending = [_pendingNames objectForKey:[volume mountPoint]];
      if (pending != nil) {
        [volume setName:pending];
      }
    }
  }
  return volumes;
}

- (NSArray *)currentVolumes
{
  return [self readVolumes];
}

- (GWVolume *)volumeAtPath:(NSString *)path
{
  GWMountEntry *entry = GWMountEntryOwningPath(path, _tableReader());

  if (entry == nil) {
    return nil;
  }
  @synchronized(_classifier) {
    return [_classifier volumeFromEntry:entry];
  }
}

#pragma mark Watching (S-PLAT-604, S-PLAT-612)

- (void)startWatching:(void (^)(GWVolumeChanges *, NSArray *))handler
{
  if (_watching) {
    return;
  }
#if defined(_WIN32)
  _watchMechanism = @"timer";
  return;
#else
  if (pipe(_stopPipe) != 0) {
    return;
  }
  _handler = [handler copy];
  _watching = YES;
  _watcherRunning = YES;
  [NSThread detachNewThreadSelector:@selector(watchLoop:) toTarget:self withObject:@(_stopPipe[0])];
#endif
}

- (void)stopWatching
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:2.0];

  if (!_watching) {
    return;
  }
  _watching = NO;
  _handler = nil;
  close(_stopPipe[1]);
  _stopPipe[1] = -1;
  /* Bounded: a watcher stuck in the kernel must not hang the caller. */
  [_watcherDone lock];
  while (_watcherRunning && [_watcherDone waitUntilDate:limit]) {
  }
  [_watcherDone unlock];
}

- (void)deliverFromWatcher
{
  NSArray *volumes;

  @synchronized(_classifier) {
    [_classifier forgetLabels];
  }
  @synchronized(_pendingNames) {
    [_pendingNames removeAllObjects];
  }
  volumes = [self readVolumes];
  /* Also in the modal modes: a disk plugged in while an alert is open
   * still gets its icon.  The announcement is taken first: the tools
   * write it before they unmount. */
  NSArray *modes = @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ];
  NSDate *when = nil;
  NSArray *announced = _announcementFile != nil ? readAnnouncements(_announcementFile, &when) : nil;
  /* Once per watcher: a note read again after the volume is back would
   * silence a later yank. */
  NSArray *note = [announced count] > 0 ? @[ announced, when ] : nil;
  if (note != nil && ![note isEqual:_lastAnnouncement]) {
    _lastAnnouncement = note;
    [self performSelectorOnMainThread:@selector(noteAnnouncement:)
                           withObject:note
                        waitUntilDone:NO
                                modes:modes];
  }
  [self performSelectorOnMainThread:@selector(applyVolumes:)
                         withObject:volumes
                      waitUntilDone:NO
                              modes:modes];
}

/* An unmount from the command line is one the user asked for; it expires
 * as one from the application does, counted from when it was written. */
- (void)noteAnnouncement:(NSArray *)announcement
{
  for (NSString *path in GWAnnouncedMountPoints([announcement firstObject], _lastVolumes)) {
    [_removals noteUserUnmountOfPath:path at:[announcement lastObject]];
  }
}

- (void)applyVolumes:(NSArray *)volumes
{
  GWVolumeChanges *changes;

  if (!_watching || _handler == nil) {
    return;
  }
  changes = [GWVolumeChanges changesFrom:_lastVolumes to:volumes];
  if ([changes isEmpty]) {
    return;
  }
  _lastVolumes = volumes;
  for (GWVolume *volume in [changes appeared]) {
    [_removals noteMountOfPath:[volume mountPoint]];
  }
  _handler(changes, volumes);
}

- (void)watchLoop:(NSNumber *)stopNumber
{
  int stop = [stopNumber intValue];

  @autoreleasepool {
    [self deliverFromWatcher];
#if defined(_WIN32)
    /* Not started on Windows (see -startWatching:). */
#elif defined(__linux__)
    {
      /* The table signals a change with an exceptional condition. */
      int table = open("/proc/self/mounts", O_RDONLY | O_CLOEXEC);
      _watchMechanism = @"poll";
      while (table >= 0) {
        struct pollfd fds[2] = { { table, POLLPRI | POLLERR, 0 }, { stop, POLLIN, 0 } };
        if (poll(fds, 2, -1) < 0) {
          if (errno == EINTR) {
            continue;
          }
          break;
        }
        /* An invalid descriptor would wake every time: a busy loop. */
        if (fds[1].revents != 0 || (fds[0].revents & POLLNVAL)) {
          break;
        }
        @autoreleasepool {
          [self deliverFromWatcher];
        }
      }
      if (table >= 0) {
        close(table);
      }
    }
#elif defined(EVFILT_FS)
    {
      int kq = kqueue();
      struct kevent changes[2], event;
      _watchMechanism = @"kqueue";
      EV_SET(&changes[0], 0, EVFILT_FS, EV_ADD | EV_CLEAR, 0, 0, NULL);
      EV_SET(&changes[1], stop, EVFILT_READ, EV_ADD, 0, 0, NULL);
      if (kq >= 0 && kevent(kq, changes, 2, NULL, 0, NULL) == 0) {
        for (;;) {
          int n = kevent(kq, NULL, 0, &event, 1, NULL);
          if (n < 0 && errno == EINTR) {
            continue;
          }
          if (n <= 0 || event.filter == EVFILT_READ) {
            break;
          }
          @autoreleasepool {
            [self deliverFromWatcher];
          }
        }
      }
      if (kq >= 0) {
        close(kq);
      }
    }
#else
    {
      /* OpenBSD has no mount event: a timer, waiting on the stop pipe. */
      int interval = (_system == GWSystemOpenBSD) ? 5000 : 1500;
      _watchMechanism = @"timer";
      for (;;) {
        struct pollfd fds[1] = { { stop, POLLIN, 0 } };
        int n = poll(fds, 1, interval);
        if (n < 0 && errno == EINTR) {
          continue;
        }
        if (n != 0) {
          break;
        }
        @autoreleasepool {
          [self deliverFromWatcher];
        }
      }
    }
#endif
    close(stop);
    [_watcherDone lock];
    _watcherRunning = NO;
    [_watcherDone broadcast];
    [_watcherDone unlock];
  }
}

#pragma mark Unmount and eject (S-PLAT-606, S-PLAT-607)

static BOOL outputSaysBusy(NSString *output)
{
  return [[output lowercaseString] rangeOfString:@"busy"].location != NSNotFound;
}

- (GWUnmountStatus)runSteps:(NSArray *)steps error:(NSString **)message
{
  NSString *output = nil;
  GWUnmountStatus result = GWUnmountFailed;

  for (NSArray *step in steps) {
    int status = _runner([step objectAtIndex:0],
                         [step subarrayWithRange:NSMakeRange(1, [step count] - 1)], &output);
    if (status == 0) {
      return GWUnmountDone;
    }
    if (message != NULL) {
      *message = output;
    }
    /* Busy as the user is busy as root too, and forcing drops what open
     * files still hold: the caller asks first. */
    if (status == GWUnmountBusy || outputSaysBusy(output)) {
      return GWUnmountBusy;
    }
    if (status == GWUnmountNotManaged) {
      result = GWUnmountNotManaged;
    }
  }
  return result;
}

- (NSArray *)stepsForUnmounting:(GWVolume *)volume force:(BOOL)force
{
  NSMutableArray *steps = [NSMutableArray array];
  NSString *umount = _toolLocator(@"umount");
  NSString *sudo = _toolLocator(@"sudo");
  NSString *path = [volume mountPoint];
  NSArray *plain = force ? @[ @"-f", path ] : @[ path ];

  if ([volume isFUSE]) {
    /* As the user who mounted it: Linux ships a FUSE tool for that, the
     * BSDs let users unmount their own mounts. */
    NSString *fuse = nil;
    if (_system == GWSystemLinux) {
      fuse = _toolLocator(@"fusermount3");
      if (fuse == nil) {
        fuse = _toolLocator(@"fusermount");
      }
    }
    if (fuse != nil) {
      [steps addObject:@[ fuse, @"-u", path ]];
    }
    else if (umount != nil) {
      [steps addObject:[@[ umount ] arrayByAddingObjectsFromArray:plain]];
    }
    return steps;
  }
  if (umount != nil) {
    [steps addObject:[@[ umount ] arrayByAddingObjectsFromArray:plain]];
    if (sudo != nil) {
      [steps addObject:[@[ sudo, @"-A", umount ] arrayByAddingObjectsFromArray:plain]];
    }
  }
  return steps;
}

- (GWUnmountStatus)unmountVolume:(GWVolume *)volume force:(BOOL)force error:(NSString **)message
{
  NSArray *steps;
  GWUnmountStatus status;

  if ([[volume mountPoint] isEqual:@"/"] || [[volume mountPoint] length] == 0) {
    if (message != NULL) {
      *message = @"The startup disk cannot be unmounted.";
    }
    return GWUnmountRefused;
  }
  steps = [self stepsForUnmounting:volume force:force];
  if ([steps count] == 0) {
    if (message != NULL) {
      *message = @"No unmount tool is installed.";
    }
    return GWUnmountFailed;
  }
  /* Recorded first: the watcher may see the removal before the tool
   * returns. */
  [_removals noteUserUnmountOfPath:[volume mountPoint] at:[NSDate date]];
  status = [self runSteps:steps error:message];
  if (status != GWUnmountDone) {
    [_removals noteUnmountFailedForPath:[volume mountPoint]];
  }
  return status;
}

- (NSArray *)ejectCommandForDisk:(NSString *)disk
{
  NSString *tool;

  if (_system == GWSystemFreeBSD) {
    tool = _toolLocator(@"camcontrol");
    return tool != nil ? @[ tool, @"eject", [disk lastPathComponent] ] : nil;
  }
  tool = _toolLocator(@"eject");
  if (tool == nil) {
    return nil;
  }
  return @[ tool, _system == GWSystemLinux ? disk : [disk lastPathComponent] ];
}

- (GWUnmountStatus)ejectVolume:(GWVolume *)volume error:(NSString **)message
{
  if ([[volume mountPoint] isEqual:@"/"]) {
    if (message != NULL) {
      *message = @"The startup disk cannot be ejected.";
    }
    return GWUnmountRefused;
  }
  if ([volume kind] != GWVolumeKindDisk || ![[volume wholeDisk] hasPrefix:@"/dev/"]) {
    return [self unmountVolume:volume force:NO error:message];
  }
  return [self ejectDisk:[volume wholeDisk] including:volume error:message];
}

- (GWUnmountStatus)ejectDisk:(NSString *)disk error:(NSString **)message
{
  return [self ejectDisk:disk including:nil error:message];
}

- (GWUnmountStatus)ejectDisk:(NSString *)disk
                   including:(GWVolume *)volume
                       error:(NSString **)message
{
  NSMutableArray *onDisk = [NSMutableArray array];
  NSArray *command;
  NSString *output = nil;

  if (volume != nil) {
    [onDisk addObject:volume];
  }
  /* The medium is powered off as a whole, so every volume on it goes
   * first. */
  for (GWVolume *other in [self readVolumes]) {
    if ([[other wholeDisk] isEqual:disk] && ![[other mountPoint] isEqual:[volume mountPoint]]) {
      if ([[other mountPoint] isEqual:@"/"]) {
        if (message != NULL) {
          *message = @"The disk holds the startup volume.";
        }
        return GWUnmountRefused;
      }
      [onDisk addObject:other];
    }
  }
  for (GWVolume *each in onDisk) {
    GWUnmountStatus status = [self unmountVolume:each force:NO error:message];
    if (status != GWUnmountDone) {
      return status;
    }
  }
  command = [self ejectCommandForDisk:disk];
  /* Most USB sticks have no medium to eject: once everything is
   * unmounted, a refusal is only noted. */
  if (command == nil) {
    if (message != NULL) {
      *message = @"No eject tool is installed; the volumes were unmounted.";
    }
    return GWUnmountDone;
  }
  if (_runner([command objectAtIndex:0],
              [command subarrayWithRange:NSMakeRange(1, [command count] - 1)], &output) != 0 &&
      message != NULL) {
    *message = output;
  }
  return GWUnmountDone;
}

#pragma mark Rename (S-PLAT-611)

static BOOL RunsAsRoot(void)
{
#if defined(_WIN32)
  return NO;
#else
  return geteuid() == 0;
#endif
}

- (BOOL)canRenameVolume:(GWVolume *)volume
{
  /* The table lists only systems whose labels read back without privilege:
   * a rename that cannot be checked would fail silently. */
  const GWFileSystemTool *tool =
      GWFileSystemToolFor([[volume fileSystemType] UTF8String], 1u << _system);
  GWVolumeKind kind = [volume kind];

  if (tool == NULL || (kind != GWVolumeKindDisk && kind != GWVolumeKindImage) ||
      ![[volume device] hasPrefix:@"/dev/"] || [volume isFUSE] || [volume readOnly] ||
      [[volume mountPoint] isEqual:@"/"]) {
    return NO;
  }
  if (tool->labelProgram != NULL &&
      _toolLocator([NSString stringWithUTF8String:tool->labelProgram]) == nil) {
    return NO;
  }
  return _renameHelperPath != nil &&
         [[NSFileManager defaultManager] isExecutableFileAtPath:_renameHelperPath] &&
         (RunsAsRoot() || _toolLocator(@"sudo") != nil);
}

- (NSString *)renameVolume:(GWVolume *)volume to:(NSString *)label error:(NSString **)message
{
  const GWFileSystemTool *tool =
      GWFileSystemToolFor([[volume fileSystemType] UTF8String], 1u << _system);
  NSString *mountPoint = [volume mountPoint];
  NSMutableArray *arguments;
  NSString *output = nil;
  NSString *moved = mountPoint;

  if (![self canRenameVolume:volume]) {
    if (message != NULL) {
      *message = GWLocalized(@"This disk cannot be renamed.", @"disk rename refusal");
    }
    return nil;
  }
  /* The caller shaped the name and showed the user the result. */
  if (![label isEqual:GWVolumeLabelForName(label, [volume fileSystemType], _system)]) {
    if (message != NULL) {
      *message = GWLocalized(@"This name cannot be used for this disk.", @"disk rename refusal");
    }
    return nil;
  }
  /* The name is one argument, never read by a shell. */
  arguments = [NSMutableArray arrayWithObjects:_renameHelperPath, [volume device], label, nil];
  if (tool->labelOffline) {
    /* Unmounted and mounted again: a folder the system named after the old
     * name follows the new one, as it would after the next insertion. */
    if ([[mountPoint lastPathComponent] isEqual:[volume name]]) {
      NSString *folder = [label stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
      folder = [folder hasPrefix:@"."]
                   ? [@"_" stringByAppendingString:[folder substringFromIndex:1]]
                   : folder;
      [arguments addObject:folder];
      moved =
          [[mountPoint stringByDeletingLastPathComponent] stringByAppendingPathComponent:folder];
    }
    [_removals noteUserUnmountOfPath:mountPoint at:[NSDate date]];
  }
  /* Root needs no elevation (a session run as root, the tests). */
  if (!RunsAsRoot()) {
    [arguments insertObjects:@[ _toolLocator(@"sudo"), @"-A" ]
                   atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 2)]];
  }
  if (_runner([arguments objectAtIndex:0],
              [arguments subarrayWithRange:NSMakeRange(1, [arguments count] - 1)], &output) != 0) {
    [_removals noteUnmountFailedForPath:mountPoint];
    if (message != NULL) {
      *message = [output
          stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
    return nil;
  }
  /* The helper falls back to the old folder when the new one is taken. */
  for (GWVolume *now in [self currentVolumes]) {
    if ([[now mountPoint] isEqual:moved]) {
      mountPoint = moved;
    }
  }
  [self noteVolumeAtPath:mountPoint renamedTo:label];
  return mountPoint;
}

- (void)noteVolumeAtPath:(NSString *)mountPoint renamedTo:(NSString *)name
{
  /* Shown at once; the real label replaces it when the table changes. */
  @synchronized(_pendingNames) {
    [_pendingNames setObject:name forKey:mountPoint];
  }
  @synchronized(_classifier) {
    [_classifier forgetLabels];
  }
}

@end
