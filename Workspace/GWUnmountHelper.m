/*
 * GWUnmountHelper.m
 *
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GWUnmountHelper.h"
#import "GWToolPath.h"
#import <AppKit/AppKit.h>

static NSString *GWTrimmedString(NSString *s)
{
  if (!s) {
    return nil;
  }
  return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

@implementation GWUnmountHelper

+ (NSString *)findSudoPath
{
  return GWPathOfTool(@"sudo");
}

+ (NSString *)pathOfHelperTool:(NSString *)name
{
  NSString *bundled = [[NSBundle mainBundle] pathForResource:name
                                                      ofType:nil
                                                 inDirectory:@"../Tools"];

  if (bundled != nil && [[NSFileManager defaultManager] isExecutableFileAtPath:bundled]) {
    return bundled;
  }
  return GWPathOfTool(name);
}

+ (BOOL)unmountFUSEPath:(NSString *)path
{
  NSString *fusermount = GWPathOfTool(@"fusermount");

  if (fusermount != nil) {
    return [self runCommand:fusermount arguments:@[ @"-u", path ] output:NULL];
  }
  return [self runCommand:GWPathOfTool(@"umount") arguments:@[ path ] output:NULL];
}

+ (BOOL)unmountAndEjectPath:(NSString *)mountPoint
{
  return [self unmountPath:mountPoint devicePath:nil eject:YES];
}

+ (BOOL)unmountPath:(NSString *)mountPoint
{
  return [self unmountPath:mountPoint devicePath:nil eject:NO];
}

+ (BOOL)unmountPath:(NSString *)mountPoint eject:(BOOL)shouldEject
{
  return [self unmountPath:mountPoint devicePath:nil eject:shouldEject];
}

+ (BOOL)unmountPath:(NSString *)mountPoint devicePath:(NSString *)devicePath eject:(BOOL)shouldEject
{
  return [self unmountPath:mountPoint devicePath:devicePath eject:shouldEject error:NULL];
}

+ (BOOL)unmountPath:(NSString *)mountPoint
          devicePath:(NSString *)devicePath
               eject:(BOOL)shouldEject
               error:(NSString **)errorString
{
  return [self unmountPath:mountPoint
                devicePath:devicePath
                     eject:shouldEject
                     force:NO
                     error:errorString];
}

+ (BOOL)unmountPath:(NSString *)mountPoint
         devicePath:(NSString *)devicePath
              eject:(BOOL)shouldEject
              force:(BOOL)force
              error:(NSString **)errorString
{
  if (!mountPoint || [mountPoint length] == 0) {
    if (errorString) {
      *errorString = NSLocalizedString(@"Invalid mount point.", @"");
    }
    return NO;
  }
  
#ifdef GW_HAVE_DISKARBITRATION
  {
    /* diskarbitrationd mounts removable media for the user at the console
     * and lets that user unmount and eject them, so umount(8) and its sudo
     * password prompt are not used for its volumes. Status 3 means it does
     * not manage this one, which then goes the way of any other mount. */
    NSString *tool = [self pathOfHelperTool:@"gw-diskarb"];
    NSMutableArray *args = [NSMutableArray array];
    NSString *daOutput = nil;
    int status;

    if (tool == nil) {
      NSLog(@"GWUnmountHelper: gw-diskarb is not installed");
      if (errorString) {
        *errorString = NSLocalizedString(@"The disk helper gw-diskarb is not installed.", @"");
      }
      return NO;
    }
    [args addObject:shouldEject ? @"eject" : @"unmount"];
    if (force) {
      [args addObject:@"-f"];
    }
    [args addObject:mountPoint];
    status = [self statusOfCommand:tool arguments:args output:&daOutput];
    if (status == 0) {
      return YES;
    }
    if (status != 3) {
      if (errorString) {
        *errorString = GWTrimmedString(daOutput) ? daOutput
          : NSLocalizedString(@"Unmount failed.", @"");
      }
      return NO;
    }
  }
#endif

  /* No will-unmount notice is posted here: the desktop and the viewers
   * observe the workspace's own notification center, so a post on the
   * default center reached nobody, and Workspace's callers tell the desktop
   * view directly (workspaceWillUnmountVolumeAtPath:). */
  BOOL unmounted = NO;
  
  /* For eject, try NSWorkspace unmountAndEjectDeviceAtPath first */
  /* For unmount-only (ISO writing, CDROM burning prep), skip to umount command */
  if (shouldEject) {
    NSWorkspace *ws = [NSWorkspace sharedWorkspace];
    unmounted = [ws unmountAndEjectDeviceAtPath:mountPoint];
    
    if (unmounted) {
      return YES;
    }
  }

  /* First without sudo, which works for volumes the user mounted, then
   * through sudo (askpass if configured via env) where it is installed. */
  NSString *lastOutput = nil;
  NSString *umountPath = GWPathOfTool(@"umount");
  NSString *sudoPath = [self findSudoPath];

  if ([self runCommand:umountPath arguments:@[ mountPoint ] output:&lastOutput]) {
    return YES;
  }
  if (sudoPath != nil
      && [self runCommand:sudoPath
                arguments:@[ @"-A", @"-E", @"umount", mountPoint ]
                   output:&lastOutput]) {
    return YES;
  }

  /* A busy volume is forced only on request: forcing drops what open files
   * still hold. A lazy unmount ("-l") is never used, since it only hides a
   * volume that stays in use, and the medium could be pulled while written. */
  if (force) {
    if ([self runCommand:umountPath arguments:@[ @"-f", mountPoint ] output:&lastOutput]) {
      return YES;
    }
    if (sudoPath != nil
        && [self runCommand:sudoPath
                  arguments:@[ @"-A", @"-E", @"umount", @"-f", mountPoint ]
                     output:&lastOutput]) {
      return YES;
    }
  }

  if (errorString) {
    if (GWTrimmedString(lastOutput)) {
      *errorString = lastOutput;
    } else {
      *errorString = NSLocalizedString(@"Unmount failed.", @"");
    }
  }
  return NO;
}

+ (BOOL)runCommand:(NSString *)launchPath arguments:(NSArray *)arguments output:(NSString **)output
{
  return [self statusOfCommand:launchPath arguments:arguments output:output] == 0;
}

+ (int)statusOfCommand:(NSString *)launchPath arguments:(NSArray *)arguments output:(NSString **)output
{
  if (output) {
    *output = nil;
  }
  /* -1 stands for "did not run", which no exit status can be. */
  if (!launchPath || [launchPath length] == 0 || !arguments) {
    return -1;
  }
  
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:launchPath];
  [task setArguments:arguments];

  /* Capture combined stdout/stderr for diagnostics and UI error strings. */
  NSPipe *pipe = [NSPipe pipe];
  [task setStandardOutput:pipe];
  [task setStandardError:pipe];

  /* Ensure askpass works if configured by the session environment. */
  NSDictionary *env = [[NSProcessInfo processInfo] environment];
  if (env) {
    [task setEnvironment:env];
  }
  
  int status = -1;
  NSData *data = nil;
  
  @try {
    [task launch];
    [task waitUntilExit];
    data = [[pipe fileHandleForReading] readDataToEndOfFile];
    status = [task terminationStatus];
  } @catch (NSException *e) {
    status = -1;
  } @finally {
    /* Ensure task is always released to prevent segfault */
    DESTROY(task);
  }

  if (output && data && [data length] > 0) {
    NSString *s = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!s) {
      s = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
    }
    if (s) {
      *output = GWTrimmedString(s);
    }
    DESTROY(s);
  }
  
  return status;
}

@end
