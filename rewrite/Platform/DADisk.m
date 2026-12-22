/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "DADisk.h"

CFStringRef const kDADiskDescriptionVolumeNameKey = GW_CF_STRING(@"DAVolumeName");
CFStringRef const kDADiskDescriptionVolumePathKey = GW_CF_STRING(@"DAVolumePath");
CFStringRef const kDADiskDescriptionVolumeKindKey = GW_CF_STRING(@"DAVolumeKind");
CFStringRef const kDADiskDescriptionMediaBSDNameKey = GW_CF_STRING(@"DAMediaBSDName");
CFStringRef const kDADiskDescriptionMediaRemovableKey = GW_CF_STRING(@"DAMediaRemovable");
CFStringRef const kDADiskDescriptionMediaEjectableKey = GW_CF_STRING(@"DAMediaEjectable");
CFStringRef const kDADiskDescriptionMediaWholeKey = GW_CF_STRING(@"DAMediaWhole");
CFStringRef const kDADiskDescriptionDeviceModelKey = GW_CF_STRING(@"DADeviceModel");
CFStringRef const kDADiskDescriptionDeviceInternalKey = GW_CF_STRING(@"DADeviceInternal");

@interface GWDADissenter : NSObject
@property (nonatomic) DAReturn status;
@property (nonatomic, copy) NSString *string;
@end

@implementation GWDADissenter
@end

static DADissenterRef Dissent(DAReturn status, NSString *string)
{
  GWDADissenter *dissenter = [[GWDADissenter alloc] init];
  dissenter.status = status;
  dissenter.string = string;
  return (__bridge_retained DADissenterRef)dissenter;
}

@class GWDASession;

/* One disk as it was when the object was made. */
@interface GWDADisk : NSObject
@property (nonatomic, strong) GWVolumes *volumes;
@property (nonatomic, weak) GWDASession *session;
@property (nonatomic, strong) GWVolume *volume; /* the one mounted from this disk, if any */
@property (nonatomic, strong) GWVolume *anchor; /* any volume on the disk, for the media flags */
@property (nonatomic, copy) NSString *bsdName;
@property (nonatomic, copy) NSDictionary *info;
- (instancetype)initWithSession:(GWDASession *)session
                        volumes:(GWVolumes *)volumes
                         volume:(GWVolume *)volume
                         anchor:(GWVolume *)anchor
                        bsdName:(NSString *)bsdName;
@end

@implementation GWDADisk

- (instancetype)initWithSession:(GWDASession *)session
                        volumes:(GWVolumes *)volumes
                         volume:(GWVolume *)volume
                         anchor:(GWVolume *)anchor
                        bsdName:(NSString *)bsdName
{
  self = [super init];
  if (self == nil) {
    return nil;
  }
  _session = session;
  _volumes = volumes;
  _volume = volume;
  _anchor = anchor ?: volume;
  _bsdName = [bsdName copy];
  NSMutableDictionary *info = [NSMutableDictionary dictionary];
  if (volume != nil) {
    info[GW_NS_STRING(kDADiskDescriptionVolumeNameKey)] = volume.name;
    info[GW_NS_STRING(kDADiskDescriptionVolumePathKey)] = [NSURL fileURLWithPath:volume.mountPoint];
    info[GW_NS_STRING(kDADiskDescriptionVolumeKindKey)] = volume.fileSystemType;
  }
  if (bsdName != nil) {
    info[GW_NS_STRING(kDADiskDescriptionMediaBSDNameKey)] = bsdName;
    info[GW_NS_STRING(kDADiskDescriptionMediaWholeKey)] =
        @([[_anchor.wholeDisk lastPathComponent] isEqual:bsdName]);
    /* Only Linux publishes the model here; elsewhere the key stays out. */
    NSString *model = [NSString
        stringWithContentsOfFile:[NSString stringWithFormat:@"/sys/block/%@/device/model",
                                                            [_anchor.wholeDisk lastPathComponent]]
                        encoding:NSUTF8StringEncoding
                           error:NULL];
    model =
        [model stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([model length] > 0) {
      info[GW_NS_STRING(kDADiskDescriptionDeviceModelKey)] = model;
    }
  }
  if (_anchor != nil) {
    info[GW_NS_STRING(kDADiskDescriptionMediaRemovableKey)] = @(_anchor.removable);
    info[GW_NS_STRING(kDADiskDescriptionMediaEjectableKey)] = @(_anchor.ejectable);
    info[GW_NS_STRING(kDADiskDescriptionDeviceInternalKey)] = @(!_anchor.removable);
  }
  _info = info;
  return self;
}

@end

enum { RegAppeared, RegDisappeared, RegChanged, RegUnmountApproval, RegEjectApproval };

@interface GWDARegistration : NSObject
@property (nonatomic) int kind;
@property (nonatomic, copy) NSDictionary *match;
@property (nonatomic, copy) NSArray *watch;
@property (nonatomic) void *callback;
@property (nonatomic) void *context;
@end

@implementation GWDARegistration
- (BOOL)matches:(GWDADisk *)disk
{
  for (NSString *key in _match) {
    if (![disk.info[key] isEqual:_match[key]]) {
      return NO;
    }
  }
  return YES;
}
@end

static NSHashTable *LiveSessions; /* weak: every session answers approval questions */

@interface GWDASession : NSObject {
  NSRunLoop *_loop;
  NSMutableArray *_modes;
  NSMutableArray *_registrations;
  NSMutableDictionary *_known; /* mount point -> disk, while scheduled */
}
@property (nonatomic, strong) GWVolumes *volumes;
- (GWDADisk *)diskForVolume:(GWVolume *)volume;
- (DADissenterRef)approvalFor:(GWDADisk *)disk kind:(int)kind;
- (void)schedule:(NSRunLoop *)loop mode:(NSString *)mode add:(BOOL)add;
- (void)add:(GWDARegistration *)registration;
- (void)removeCallback:(void *)callback context:(void *)context;
- (void)complete:(GWDADisk *)disk
       dissenter:(DADissenterRef)dissenter
        callback:(DADiskMountCallback)callback
         context:(void *)context;
@end

@implementation GWDASession

+ (void)initialize
{
  LiveSessions = [NSHashTable weakObjectsHashTable];
}

- (instancetype)initWithVolumes:(GWVolumes *)volumes
{
  self = [super init];
  if (self != nil) {
    _volumes = volumes;
    _modes = [NSMutableArray array];
    _registrations = [NSMutableArray array];
    _known = [NSMutableDictionary dictionary];
    [LiveSessions addObject:self];
  }
  return self;
}

- (void)dealloc
{
  [_volumes stopWatching];
}

- (GWDADisk *)diskForVolume:(GWVolume *)volume
{
  NSString *device = volume.device;
  return [[GWDADisk alloc]
      initWithSession:self
              volumes:_volumes
               volume:volume
               anchor:nil
              bsdName:[device hasPrefix:@"/dev/"] ? [device lastPathComponent] : nil];
}

- (void)invoke:(void (^)(void))block
{
  block();
}

/* Callbacks run on the scheduled loop, never on the thread that asked. */
- (void)post:(void (^)(void))block
{
  [_loop performSelector:@selector(invoke:) target:self argument:[block copy] order:0 modes:_modes];
}

- (void)tell:(GWDARegistration *)registration disk:(GWDADisk *)disk keys:(NSArray *)keys
{
  void *callback = registration.callback;
  void *context = registration.context;
  [self post:^{
    if (registration.kind == RegChanged) {
      ((DADiskDescriptionChangedCallback)callback)((__bridge DADiskRef)disk, GW_CF_ARRAY(keys), context);
    }
    else {
      ((DADiskAppearedCallback)callback)((__bridge DADiskRef)disk, context);
    }
  }];
}

/* kind is appeared, disappeared or changed; keys are the changed ones. */
- (void)notify:(int)kind disk:(GWDADisk *)disk changedKeys:(NSArray *)changed
{
  for (GWDARegistration *registration in [_registrations copy]) {
    NSArray *keys = changed;
    if (registration.kind == RegChanged && registration.watch != nil) {
      keys = [changed
          filteredArrayUsingPredicate:[NSPredicate
                                          predicateWithFormat:@"SELF IN %@", registration.watch]];
    }
    if (registration.kind == kind && [registration matches:disk] &&
        (kind != RegChanged || [keys count] > 0)) {
      [self tell:registration disk:disk keys:keys];
    }
  }
}

- (void)volumesChanged:(GWVolumeChanges *)changes
{
  for (GWVolume *volume in changes.disappeared) {
    GWDADisk *disk = _known[volume.mountPoint];
    [_known removeObjectForKey:volume.mountPoint];
    if (disk != nil) {
      [self notify:RegDisappeared disk:disk changedKeys:nil];
    }
  }
  for (GWVolume *volume in changes.appeared) {
    /* The watcher's first report repeats what scheduling announced. */
    if (_known[volume.mountPoint] != nil) {
      continue;
    }
    GWDADisk *disk = [self diskForVolume:volume];
    _known[volume.mountPoint] = disk;
    [self notify:RegAppeared disk:disk changedKeys:nil];
  }
  for (GWVolume *volume in changes.changed) {
    GWDADisk *disk = [self diskForVolume:volume];
    NSDictionary *before = [_known[volume.mountPoint] info];
    NSMutableArray *keys = [NSMutableArray array];
    for (NSString *key in [before.allKeys arrayByAddingObjectsFromArray:disk.info.allKeys]) {
      if (![before[key] isEqual:disk.info[key]] && ![keys containsObject:key]) {
        [keys addObject:key];
      }
    }
    _known[volume.mountPoint] = disk;
    [self notify:RegChanged disk:disk changedKeys:keys];
  }
}

- (void)schedule:(NSRunLoop *)loop mode:(NSString *)mode add:(BOOL)add
{
  if (loop == nil || mode == nil || (_loop != nil && _loop != loop)) {
    return;
  }
  if (!add) {
    [_modes removeObject:mode];
    if ([_modes count] == 0) {
      [_volumes stopWatching];
      _loop = nil;
      [_known removeAllObjects];
    }
    return;
  }
  BOOL first = _loop == nil;
  _loop = loop;
  if (![_modes containsObject:mode]) {
    [_modes addObject:mode];
  }
  if (!first) {
    return;
  }
  /* What is mounted now appears first, then the table is watched. */
  for (GWVolume *volume in [_volumes currentVolumes]) {
    GWDADisk *disk = [self diskForVolume:volume];
    _known[volume.mountPoint] = disk;
    [self notify:RegAppeared disk:disk changedKeys:nil];
  }
  __weak GWDASession *weakSelf = self;
  [_volumes startWatching:^(GWVolumeChanges *changes, NSArray *volumes) {
    [weakSelf volumesChanged:changes];
  }];
}

- (void)add:(GWDARegistration *)registration
{
  [_registrations addObject:registration];
  if (registration.kind == RegAppeared) {
    for (GWDADisk *disk in [_known allValues]) {
      if ([registration matches:disk]) {
        [self tell:registration disk:disk keys:nil];
      }
    }
  }
}

- (void)removeCallback:(void *)callback context:(void *)context
{
  for (GWDARegistration *registration in [_registrations copy]) {
    if (registration.callback == callback && registration.context == context) {
      [_registrations removeObject:registration];
    }
  }
}

/* The first dissent of any live session, +1, or NULL when all approve. */
- (DADissenterRef)approvalFor:(GWDADisk *)disk kind:(int)kind
{
  for (GWDASession *session in [LiveSessions allObjects]) {
    for (GWDARegistration *registration in [session->_registrations copy]) {
      if (registration.kind == kind && [registration matches:disk]) {
        DADissenterRef dissenter = ((DADiskApprovalCallback)registration.callback)(
            (__bridge DADiskRef)disk, registration.context);
        if (dissenter != NULL) {
          return dissenter;
        }
      }
    }
  }
  return NULL;
}

/* Answers the completion callback on the loop; dissenter is consumed. */
- (void)complete:(GWDADisk *)disk
       dissenter:(DADissenterRef)dissenter
        callback:(DADiskMountCallback)callback
         context:(void *)context
{
  id held = (__bridge_transfer id)dissenter;
  if (callback != NULL) {
    [self post:^{
      callback((__bridge DADiskRef)disk, (__bridge DADissenterRef)held, context);
    }];
  }
}

@end

static DADissenterRef DissenterOf(GWUnmountStatus status, NSString *message)
{
  switch (status) {
    case GWUnmountDone:
      return NULL;
    case GWUnmountBusy:
      return Dissent(kDAReturnBusy, message);
    case GWUnmountRefused:
      return Dissent(kDAReturnNotPermitted, message);
    default:
      return Dissent(kDAReturnError, message);
  }
}

/* A disk whose session is gone has nobody to tell. */
static void Finish(GWDADisk *disk, DADissenterRef dissenter, DADiskMountCallback callback,
                   void *context)
{
  if (disk.session == nil) {
    (void)(__bridge_transfer id)dissenter;
    return;
  }
  [disk.session complete:disk dissenter:dissenter callback:callback context:context];
}

static GWDASession *SessionOf(DASessionRef session)
{
  return (__bridge GWDASession *)session;
}

static GWDADisk *DiskOf(DADiskRef disk)
{
  return (__bridge GWDADisk *)disk;
}

DASessionRef DASessionCreateWithVolumes(CFAllocatorRef allocator, GWVolumes *volumes)
{
  return (__bridge_retained DASessionRef)[[GWDASession alloc] initWithVolumes:volumes];
}

DASessionRef DASessionCreate(CFAllocatorRef allocator)
{
  return DASessionCreateWithVolumes(allocator, [GWVolumes systemVolumes]);
}

void DARelease(const void *object)
{
  (void)(__bridge_transfer id)object;
}

void DASessionScheduleWithRunLoop(DASessionRef session, CFRunLoopRef runLoop,
                                  CFStringRef runLoopMode)
{
  [SessionOf(session) schedule:GW_NS_RUNLOOP(runLoop) mode:GW_NS_STRING(runLoopMode) add:YES];
}

void DASessionUnscheduleFromRunLoop(DASessionRef session, CFRunLoopRef runLoop,
                                    CFStringRef runLoopMode)
{
  [SessionOf(session) schedule:GW_NS_RUNLOOP(runLoop) mode:GW_NS_STRING(runLoopMode) add:NO];
}

DADiskRef DADiskCreateFromBSDName(CFAllocatorRef allocator, DASessionRef session, const char *name)
{
  GWDASession *owner = SessionOf(session);
  NSString *bsd = name != NULL ? [NSString stringWithUTF8String:name] : nil;
  if (owner == nil || [bsd length] == 0 || [bsd rangeOfString:@"/"].location != NSNotFound) {
    return NULL;
  }
  NSString *device = [@"/dev" stringByAppendingPathComponent:bsd];
  GWVolume *anchor = nil;
  for (GWVolume *volume in [owner.volumes currentVolumes]) {
    if ([volume.device isEqual:device]) {
      return (__bridge_retained DADiskRef)[[GWDADisk alloc] initWithSession:owner
                                                                    volumes:owner.volumes
                                                                     volume:volume
                                                                     anchor:nil
                                                                    bsdName:bsd];
    }
    if ([volume.wholeDisk isEqual:device]) {
      anchor = volume;
    }
  }
  /* A whole disk with nothing mounted still exists as a device. */
  if (anchor == nil && ![[NSFileManager defaultManager] fileExistsAtPath:device]) {
    return NULL;
  }
  return (__bridge_retained DADiskRef)[[GWDADisk alloc] initWithSession:owner
                                                                volumes:owner.volumes
                                                                 volume:nil
                                                                 anchor:anchor
                                                                bsdName:bsd];
}

DADiskRef DADiskCreateFromVolumePath(CFAllocatorRef allocator, DASessionRef session, CFURLRef path)
{
  GWDASession *owner = SessionOf(session);
  NSURL *url = GW_NS_URL(path);
  GWVolume *volume = [url isFileURL] ? [owner.volumes volumeAtPath:[url path]] : nil;
  return volume == nil ? NULL : (__bridge_retained DADiskRef)[owner diskForVolume:volume];
}

const char *DADiskGetBSDName(DADiskRef disk)
{
  return [DiskOf(disk).bsdName UTF8String];
}

CFDictionaryRef DADiskCopyDescription(DADiskRef disk)
{
  return GW_CF_DICT(DiskOf(disk).info);
}

static void Register(DASessionRef session, int kind, CFDictionaryRef match, CFArrayRef watch,
                     void *callback, void *context)
{
  GWDARegistration *registration = [[GWDARegistration alloc] init];
  registration.kind = kind;
  registration.match = GW_NS_DICT(match);
  registration.watch = GW_NS_ARRAY(watch);
  registration.callback = callback;
  registration.context = context;
  [SessionOf(session) add:registration];
}

void DARegisterDiskAppearedCallback(DASessionRef session, CFDictionaryRef match,
                                    DADiskAppearedCallback callback, void *context)
{
  Register(session, RegAppeared, match, nil, (void *)callback, context);
}

void DARegisterDiskDisappearedCallback(DASessionRef session, CFDictionaryRef match,
                                       DADiskDisappearedCallback callback, void *context)
{
  Register(session, RegDisappeared, match, nil, (void *)callback, context);
}

void DARegisterDiskDescriptionChangedCallback(DASessionRef session, CFDictionaryRef match,
                                              CFArrayRef watch,
                                              DADiskDescriptionChangedCallback callback,
                                              void *context)
{
  Register(session, RegChanged, match, watch, (void *)callback, context);
}

void DARegisterDiskUnmountApprovalCallback(DASessionRef session, CFDictionaryRef match,
                                           DADiskApprovalCallback callback, void *context)
{
  Register(session, RegUnmountApproval, match, nil, (void *)callback, context);
}

void DARegisterDiskEjectApprovalCallback(DASessionRef session, CFDictionaryRef match,
                                         DADiskApprovalCallback callback, void *context)
{
  Register(session, RegEjectApproval, match, nil, (void *)callback, context);
}

void DAUnregisterCallback(DASessionRef session, void *callback, void *context)
{
  [SessionOf(session) removeCallback:callback context:context];
}

void DADiskMount(DADiskRef disk, CFURLRef path, uint32_t options, DADiskMountCallback callback,
                 void *context)
{
  GWDADisk *target = DiskOf(disk);
  Finish(target,
         target.volume != nil ? Dissent(kDAReturnBusy, @"The disk is mounted already.")
                              : Dissent(kDAReturnNotPermitted, @"Mounting is not offered."),
         callback, context);
}

void DADiskUnmount(DADiskRef disk, uint32_t options, DADiskUnmountCallback callback, void *context)
{
  GWDADisk *target = DiskOf(disk);
  GWDASession *session = target.session;
  NSMutableArray *volumes = [NSMutableArray array];
  DADissenterRef dissenter = NULL;
  NSString *message = nil;

  if (session == nil) {
    return; /* nobody to tell and nobody to ask */
  }
  if (options & kDADiskUnmountOptionWholeDisk) {
    for (GWVolume *volume in [target.volumes currentVolumes]) {
      if ([volume.wholeDisk isEqual:target.anchor.wholeDisk]) {
        [volumes addObject:volume];
      }
    }
  }
  else if (target.volume != nil) {
    [volumes addObject:target.volume];
  }
  if ([volumes count] == 0) {
    dissenter = Dissent(kDAReturnNotMounted, @"Nothing is mounted.");
  }
  /* Everyone is asked before anything is unmounted. */
  for (GWVolume *volume in volumes) {
    dissenter =
        dissenter ?: [session approvalFor:[session diskForVolume:volume] kind:RegUnmountApproval];
  }
  for (GWVolume *volume in volumes) {
    dissenter =
        dissenter
            ?: DissenterOf([target.volumes unmountVolume:volume
                                                   force:(options & kDADiskUnmountOptionForce) != 0
                                                   error:&message],
                           message);
  }
  Finish(target, dissenter, callback, context);
}

void DADiskEject(DADiskRef disk, uint32_t options, DADiskEjectCallback callback, void *context)
{
  GWDADisk *target = DiskOf(disk);
  GWDASession *session = target.session;
  NSString *message = nil;
  DADissenterRef dissenter;

  if (session == nil) {
    return;
  }
  dissenter = [session approvalFor:target kind:RegEjectApproval];

  if (dissenter == NULL && target.volume != nil) {
    dissenter = [session approvalFor:target kind:RegUnmountApproval];
  }
  if (dissenter == NULL && target.volume != nil) {
    dissenter = DissenterOf([target.volumes ejectVolume:target.volume error:&message], message);
  }
  else if (dissenter == NULL) {
    dissenter =
        target.bsdName == nil
            ? Dissent(kDAReturnBadArgument, @"The disk has no device.")
            : DissenterOf([target.volumes
                              ejectDisk:[@"/dev" stringByAppendingPathComponent:target.bsdName]
                                  error:&message],
                          message);
  }
  Finish(target, dissenter, callback, context);
}

DADissenterRef DADissenterCreate(CFAllocatorRef allocator, DAReturn status, CFStringRef string)
{
  return Dissent(status, GW_NS_STRING(string));
}

DAReturn DADissenterGetStatus(DADissenterRef dissenter)
{
  return ((__bridge GWDADissenter *)dissenter).status;
}

CFStringRef DADissenterGetStatusString(DADissenterRef dissenter)
{
  return GW_CF_STRING(((__bridge GWDADissenter *)dissenter).string);
}
