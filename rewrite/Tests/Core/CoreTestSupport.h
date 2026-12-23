/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Fixtures shared by the Core tests: temporary folders, a change source the
 * test fires by hand, and an observer that records what it is told. */

#import "GWFolderModel.h"
#import "GWItem.h"
#import <Foundation/Foundation.h>
#if defined(__linux__)
#import <sys/xattr.h>
#endif

static inline NSString *MakeTempFolder(void)
{
  NSString *path = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"gwcore-%@", [[NSProcessInfo processInfo]
                                                                            globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  /* Resolved once so the model's own path form matches what tests compare. */
  return [path stringByResolvingSymlinksInPath];
}

static inline void RemoveFolder(NSString *path)
{
  [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
}

static inline void WriteFile(NSString *folder, NSString *name, NSUInteger bytes)
{
  NSData *data = [NSMutableData dataWithLength:bytes];
  [data writeToFile:[folder stringByAppendingPathComponent:name] atomically:NO];
}

static inline void MakeFolder(NSString *folder, NSString *name)
{
  [[NSFileManager defaultManager] createDirectoryAtPath:[folder stringByAppendingPathComponent:name]
                            withIntermediateDirectories:NO
                                             attributes:nil
                                                  error:NULL];
}

static inline void SpinRunLoop(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

/* Runs a shell command; its exit status. */
static inline int RunShell(NSString *command)
{
  NSTask *task = [NSTask launchedTaskWithLaunchPath:@"/bin/sh" arguments:@[ @"-c", command ]];
  [task waitUntilExit];
  return [task terminationStatus];
}

/* Mounts exported through sshfs, served by a local sftp server, as a
 * network share another machine could change: the server's side is
 * exported, this machine's is the returned folder.  The caches of sshfs
 * and the kernel are off, as they would hide the server's changes from
 * anybody for their lifetime.  nil where sshfs, fusermount or an sftp
 * server is missing.  UnmountShare undoes it. */
static inline NSString *MountShare(NSString *exported)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *server = nil;
  for (NSString *candidate in @[
         @"/usr/lib/openssh/sftp-server", @"/usr/libexec/sftp-server",
         @"/usr/lib/ssh/sftp-server", @"/usr/libexec/openssh/sftp-server"
       ]) {
    if ([fm isExecutableFileAtPath:candidate]) {
      server = candidate;
    }
  }
  if (server == nil || ![fm fileExistsAtPath:@"/dev/fuse"] ||
      RunShell(@"command -v sshfs >/dev/null && command -v fusermount >/dev/null") != 0) {
    return nil;
  }
  NSString *mount = MakeTempFolder();
  NSString *ssh = [mount stringByAppendingString:@".ssh"];
  [[NSString stringWithFormat:@"#!/bin/sh\nexec %@\n", server] writeToFile:ssh
                                                                atomically:NO
                                                                  encoding:NSUTF8StringEncoding
                                                                     error:NULL];
  [fm setAttributes:@{NSFilePosixPermissions : @0755} ofItemAtPath:ssh error:NULL];
  if (RunShell([NSString stringWithFormat:@"sshfs -o ssh_command=%@ -o dir_cache=no "
                                          @"-o attr_timeout=0 x:%@ %@",
                                          ssh, exported, mount]) != 0) {
    [fm removeItemAtPath:ssh error:NULL];
    RemoveFolder(mount);
    return nil;
  }
  return mount;
}

static inline void UnmountShare(NSString *mount)
{
  RunShell([NSString stringWithFormat:@"fusermount -u %@", mount]);
  [[NSFileManager defaultManager] removeItemAtPath:[mount stringByAppendingString:@".ssh"]
                                             error:NULL];
  RemoveFolder(mount);
}

/* Writes a FinderInfo value with the given label; NO where the platform
 * has no extended attributes or the file system refuses them. */
static inline BOOL WriteLabel(NSString *path, int label)
{
#if defined(__linux__)
  unsigned char info[32] = { 0 };
  info[9] = (unsigned char)(label << 1);
  return setxattr([path fileSystemRepresentation], "user.com.apple.FinderInfo", info, sizeof(info),
                  0) == 0;
#else
  return NO;
#endif
}

static inline NSArray *NamesOf(NSArray *items)
{
  return [items valueForKey:@"name"];
}

@interface FakeChangeSource : NSObject <GWChangeSource>
@property (nonatomic, readonly) NSUInteger watchCount; /* watchPath: calls made */
@property (nonatomic, readonly) NSUInteger activeWatches;
- (void)fire:(NSSet *)names forPath:(NSString *)path;
@end

@implementation FakeChangeSource {
  NSMutableDictionary *_handlers;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _handlers = [[NSMutableDictionary alloc] init];
  }
  return self;
}

- (id)watchPath:(NSString *)path handler:(GWChangeHandler)handler
{
  _watchCount++;
  [_handlers setObject:[handler copy] forKey:path];
  return path;
}

- (void)unwatch:(id)token
{
  [_handlers removeObjectForKey:token];
}

- (NSUInteger)activeWatches
{
  return [_handlers count];
}

- (void)fire:(NSSet *)names forPath:(NSString *)path
{
  GWChangeHandler handler = [_handlers objectForKey:path];
  if (handler != nil) {
    handler(names);
  }
}

@end

@interface RecordingObserver : NSObject <GWFolderModelObserver>
@property (nonatomic, readonly) NSMutableArray *batches;
@property (nonatomic, readonly) NSUInteger vanishCount;
@property (nonatomic, readonly) NSMutableArray *movedFrom;
@end

@implementation RecordingObserver

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _batches = [[NSMutableArray alloc] init];
    _movedFrom = [[NSMutableArray alloc] init];
  }
  return self;
}

- (void)folderModel:(GWFolderModel *)model didChange:(GWFolderChange *)change
{
  [_batches addObject:change];
}

- (void)folderModelDidVanish:(GWFolderModel *)model
{
  _vanishCount++;
}

- (void)folderModel:(GWFolderModel *)model didMoveFromPath:(NSString *)oldPath
{
  [_movedFrom addObject:oldPath];
}

@end
