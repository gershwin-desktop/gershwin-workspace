/*
 * gw-diskarb - unmounts, ejects and watches disks through DiskArbitration.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 *
 * Usage: gw-diskarb unmount [-f] <mount point or /dev node>
 *        gw-diskarb eject [-f] <mount point or /dev node>
 *        gw-diskarb watch
 *
 * NextBSD's diskarbitrationd mounts removable media on /Volumes for the
 * console user and lets that user unmount and eject them without root, so
 * this replaces umount(8) through sudo and its password prompt there. It is
 * a separate process because libDiskArbitration needs the system's own
 * CoreFoundation and libdispatch, whose symbols clash with GNUstep's
 * corebase and libdispatch inside one process.
 *
 * "watch" prints one line per disk that appears, disappears or gets a new
 * mount point ("appeared da0s1", "disappeared da0", "changed da0s1"), so a
 * GNUstep app can refresh at once instead of polling. It exits when its
 * standard input reaches end of file, which is how its parent's exit (or
 * closing of the pipe) ends it.
 *
 * Exit status: 0 done, 1 refused or failed (the reason on stderr), 2 usage,
 * 3 the path is no volume or disk diskarbitrationd manages, so the caller
 * has to unmount it by the means it uses for any other mount, 4 a volume
 * is still in use, which callers tell apart to say so.
 */

#include <DiskArbitration/DiskArbitration.h>
#include <DiskArbitration/DiskArbitrationPrivate.h>
#include <dispatch/dispatch.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static DASessionRef session;
static int forced = 0;

static void printDissenter(const char *what, DADissenterRef dissenter)
{
  CFStringRef reason = DADissenterGetStatusString(dissenter);
  const char *busy = "";
  char text[512];

  /* Said in words, for the person and for callers that look for it. */
  if (DADissenterGetStatus(dissenter) == kDAReturnBusy)
    {
      busy = "the volume is busy: ";
    }
  if (reason != NULL
      && CFStringGetCString(reason, text, sizeof(text), kCFStringEncodingUTF8))
    {
      fprintf(stderr, "%s failed: %s%s\n", what, busy, text);
    }
  else
    {
      fprintf(stderr, "%s failed: %sstatus 0x%08x\n", what, busy,
              (unsigned int)DADissenterGetStatus(dissenter));
    }
}

/* Once every volume is unmounted the disk is safe to pull, so a disk that
 * refuses the eject itself (most USB sticks have no media to eject) is not
 * a failure; only the reason is noted. */
static void ejected(DADiskRef disk, DADissenterRef dissenter, void *context)
{
  (void)disk;
  (void)context;
  if (dissenter != NULL)
    {
      printDissenter("Eject", dissenter);
    }
  exit(0);
}

static int exitStatusOf(DADissenterRef dissenter)
{
  switch (DADissenterGetStatus(dissenter))
    {
      case kDAReturnNotFound:
        return 3;
      case kDAReturnBusy:
        return 4;
      default:
        return 1;
    }
}

static void unmounted(DADiskRef disk, DADissenterRef dissenter, void *context)
{
  int eject = (context != NULL);

  /* A disk with nothing mounted on it can still be ejected. */
  if (dissenter != NULL && eject
      && DADissenterGetStatus(dissenter) == kDAReturnNotMounted)
    {
      dissenter = NULL;
    }
  if (dissenter != NULL)
    {
      printDissenter("Unmount", dissenter);
      exit(exitStatusOf(dissenter));
    }
  if (!eject)
    {
      exit(0);
    }
  DADiskEject(disk, kDADiskEjectOptionDefault, ejected, NULL);
}

static DADiskRef copyDiskAtPath(const char *path)
{
  CFURLRef url;
  DADiskRef disk;

  /* Disk Utility names disks by their device node, also when nothing on
   * them is mounted. */
  if (strncmp(path, "/dev/", 5) == 0)
    {
      return DADiskCreateFromBSDName(kCFAllocatorDefault, session, path + 5);
    }
  url = CFURLCreateFromFileSystemRepresentation(kCFAllocatorDefault,
                                                (const UInt8 *)path,
                                                (CFIndex)strlen(path), true);
  if (url == NULL)
    {
      return NULL;
    }
  disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url);
  CFRelease(url);
  return disk;
}

static int startUnmount(const char *path, int eject)
{
  DADiskRef volume = copyDiskAtPath(path);
  DADiskRef target;
  DADiskRef whole;
  DADiskUnmountOptions options = kDADiskUnmountOptionDefault;

  if (volume == NULL)
    {
      fprintf(stderr, "%s is not a volume or disk DiskArbitration "
              "manages\n", path);
      return 3;
    }
  if (forced)
    {
      options |= kDADiskUnmountOptionForce;
    }

  /* Ejecting powers off the whole medium, so every volume on it has to go
   * first, not only the one whose icon was chosen. */
  if (eject)
    {
      target = DADiskCopyWholeDisk(volume);
      CFRelease(volume);
      if (target == NULL)
        {
          fprintf(stderr, "%s has no whole disk to eject\n", path);
          return 1;
        }
      options |= kDADiskUnmountOptionWhole;
    }
  else
    {
      target = volume;
      /* A whole disk named by its node stands for every volume on it. */
      whole = DADiskCopyWholeDisk(volume);
      if (whole != NULL)
        {
          if (CFEqual(whole, volume))
            {
              options |= kDADiskUnmountOptionWhole;
            }
          CFRelease(whole);
        }
    }
  DADiskUnmount(target, options, unmounted, eject ? (void *)1 : NULL);
  CFRelease(target);
  return 0;
}

static void report(const char *event, DADiskRef disk)
{
  const char *name = DADiskGetBSDName(disk);

  /* Only disks backed by a device node concern the callers. */
  if (name == NULL)
    {
      return;
    }
  printf("%s %s\n", event, name);
  fflush(stdout);
}

static void diskAppeared(DADiskRef disk, void *context)
{
  (void)context;
  report("appeared", disk);
}

static void diskDisappeared(DADiskRef disk, void *context)
{
  (void)context;
  report("disappeared", disk);
}

static void diskChanged(DADiskRef disk, CFArrayRef keys, void *context)
{
  (void)keys;
  (void)context;
  report("changed", disk);
}

static void startWatch(void)
{
  DARegisterDiskAppearedCallback(session, NULL, diskAppeared, NULL);
  DARegisterDiskDisappearedCallback(session, NULL, diskDisappeared, NULL);
  DARegisterDiskDescriptionChangedCallback(session, NULL,
                                           kDADiskDescriptionWatchVolumePath,
                                           diskChanged, NULL);

  /* A watcher must outlive a diskarbitrationd restart (launchd keeps it
   * alive), or the app would silently stop hearing of disks. */
  DASessionKeepAlive(session, dispatch_get_main_queue());
}

static void inputReady(void *context)
{
  char buffer[256];
  ssize_t got = read(STDIN_FILENO, buffer, sizeof(buffer));

  (void)context;
  if (got <= 0)
    {
      exit(0);
    }
}

static int usage(void)
{
  fprintf(stderr, "usage: gw-diskarb unmount [-f] <mount point or /dev node>\n"
                  "       gw-diskarb eject [-f] <mount point or /dev node>\n"
                  "       gw-diskarb watch\n");
  return 2;
}

int main(int argc, char *argv[])
{
  const char *command;
  int arg = 2;
  int status;

  if (argc < 2)
    {
      return usage();
    }
  command = argv[1];

  session = DASessionCreate(kCFAllocatorDefault);
  if (session == NULL)
    {
      fprintf(stderr, "Cannot connect to diskarbitrationd\n");
      return 1;
    }
  DASessionSetDispatchQueue(session, dispatch_get_main_queue());

  if (strcmp(command, "watch") == 0)
    {
      dispatch_source_t input;

      if (argc != 2)
        {
          return usage();
        }
      setvbuf(stdout, NULL, _IOLBF, 0);
      startWatch();
      input = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO,
                                     0, dispatch_get_main_queue());
      dispatch_source_set_event_handler_f(input, inputReady);
      dispatch_resume(input);
      dispatch_main();
    }

  if (strcmp(command, "unmount") != 0 && strcmp(command, "eject") != 0)
    {
      return usage();
    }
  if (arg < argc && strcmp(argv[arg], "-f") == 0)
    {
      forced = 1;
      arg++;
    }
  if (arg != argc - 1)
    {
      return usage();
    }
  status = startUnmount(argv[arg], strcmp(command, "eject") == 0);
  if (status != 0)
    {
      return status;
    }
  dispatch_main();
  return 0;
}
