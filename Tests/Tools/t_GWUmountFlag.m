/* t_GWUmountFlag.m - the umount and eject wrappers note an unmount for the
 * desktop without ever writing through a link another user planted in
 * /tmp, the desktop takes no note it did not write, and only the empty
 * directory of a volume is removed after the unmount.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#include "GWUmountFlag.h"
#include "GWUmountMountPoint.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <sys/time.h>

static const char *Victim = "precious contents\n";

static char dir[PATH_MAX];

static void writeFile(const char *path, const char *contents)
{
  FILE *f = fopen(path, "w");

  fputs(contents, f);
  fclose(f);
}

/* The whole file, or "" when it cannot be read. */
static NSString *contentsOf(const char *path)
{
  NSString *s = [NSString stringWithContentsOfFile:[NSString stringWithUTF8String:path]
                                          encoding:NSUTF8StringEncoding
                                             error:NULL];
  return s != nil ? s : @"";
}

static void pathIn(char *buffer, const char *name)
{
  snprintf(buffer, PATH_MAX, "%s/%s", dir, name);
}

static void makeOld(const char *path)
{
  struct timeval times[2];

  gettimeofday(&times[0], NULL);
  times[0].tv_sec -= 2 * GWUmountFlagMaxAge;
  times[1] = times[0];
  utimes(path, times);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  BOOL root = (geteuid() == 0);
  char flag[PATH_MAX];
  char victim[PATH_MAX];
  char path[PATH_MAX];
  char other[PATH_MAX];
  char *read;
  struct stat st;
  time_t now = time(NULL);
  uid_t uid;
  gid_t gid;

  /* Not NSTemporaryDirectory(): that is private to root when the test runs
   * as root, and the other user written as below needs to get in. */
  snprintf(dir, sizeof(dir), "/tmp/gwumountflag-XXXXXX");
  if (mkdtemp(dir) == NULL) {
    perror("mkdtemp");
    return 1;
  }
  /* Sticky and open to all, like /tmp, so a user other than root can write
   * into it when the test runs as root. */
  chmod(dir, 01777);
  pathIn(flag, "flag");
  pathIn(victim, "victim");

  START_SET("a planted symbolic link is never followed")
  writeFile(victim, Victim);
  symlink(victim, flag);
  PASS(GWUmountFlagWrite(flag, "/media/disk", now) == GWUmountFlagRefused,
       "writing through a symbolic link is refused");
  PASS_EQUAL(contentsOf(victim), @(Victim), "the file the link points to is unchanged");
  PASS(lstat(flag, &st) == 0 && S_ISLNK(st.st_mode), "the link is left as it is");

  GWUmountFlagRecord(flag, "/media/disk");
  PASS_EQUAL(contentsOf(victim), @(Victim),
             "noting an unmount as the wrappers do leaves the linked file unchanged");
  unlink(flag);
  PASS_EQUAL(contentsOf(victim), @(Victim), "the file the link points to is still there");

  writeFile(flag, "/media/disk\n");
  unlink(victim);
  symlink(flag, victim);
  PASS(GWUmountFlagRead(victim, getuid(), now) == NULL,
       "the desktop does not read a note through a symbolic link");
  unlink(victim);
  unlink(flag);
  END_SET("a planted symbolic link is never followed")

  START_SET("a hard link to another file is not written into")
  writeFile(victim, Victim);
  link(victim, flag);
  PASS(GWUmountFlagWrite(flag, "/media/disk", now) == GWUmountFlagRefused,
       "writing into a file with a second name is refused");
  PASS_EQUAL(contentsOf(victim), @(Victim), "the linked file is unchanged");
  PASS(GWUmountFlagRead(flag, getuid(), now) == NULL,
       "the desktop does not read a file with a second name");
  unlink(flag);
  unlink(victim);
  END_SET("a hard link to another file is not written into")

  START_SET("the note of an unmount suppresses the alert")
  PASS(GWUmountFlagWrite(flag, "/media/disk", now) == GWUmountFlagWritten, "the note is written");
  PASS(stat(flag, &st) == 0 && S_ISREG(st.st_mode) && st.st_uid == geteuid() &&
           (st.st_mode & 0777) == 0644,
       "into a regular file of the writer's own that every desktop can read");
  PASS_EQUAL(contentsOf(flag), @"/media/disk\n", "one path per line");
  read = GWUmountFlagRead(flag, getuid(), now);
  PASS(read != NULL && GWUmountFlagListsPath(read, "/media/disk"),
       "the desktop finds the volume in the note, so it shows no alert");
  PASS(read != NULL && !GWUmountFlagListsPath(read, "/media/dis") &&
           !GWUmountFlagListsPath(read, "/media/disk2"),
       "and no other volume");
  free(read);

  PASS(GWUmountFlagWrite(flag, "/media/second disk", now) == GWUmountFlagWritten,
       "a second unmount right after is noted too");
  read = GWUmountFlagRead(flag, getuid(), now);
  PASS(read != NULL && GWUmountFlagListsPath(read, "/media/disk") &&
           GWUmountFlagListsPath(read, "/media/second disk"),
       "both volumes are in the note");
  free(read);
  PASS(GWUmountFlagWrite(flag, "/media/bad\nline", now) == GWUmountFlagFailed,
       "a path with a line break is not written");

  makeOld(flag);
  PASS(GWUmountFlagRead(flag, getuid(), now) == NULL,
       "a note older than the time limit is not taken");
  PASS(GWUmountFlagWrite(flag, "/media/third", now) == GWUmountFlagWritten &&
           [contentsOf(flag) isEqualToString:@"/media/third\n"],
       "an old note is replaced, not added to");
  END_SET("the note of an unmount suppresses the alert")

  START_SET("a note of another user is not taken")
  if (root) {
    chown(flag, 12345, 12345);
    PASS(GWUmountFlagRead(flag, 54321, now) == NULL,
         "the desktop does not take a note another user wrote");
    PASS(GWUmountFlagWrite(flag, "/media/disk", now) == GWUmountFlagRefused,
         "root does not write into another user's file");
    PASS_EQUAL(contentsOf(flag), @"/media/third\n", "which stays as it was");
    read = GWUmountFlagRead(flag, 12345, now);
    PASS(read != NULL, "the user who wrote it takes it");
    free(read);
  }
  else {
    PASS(GWUmountFlagRead(flag, getuid() + 1, now) == NULL,
         "the desktop does not take a note another user wrote");
  }
  unlink(flag);
  END_SET("a note of another user is not taken")

  START_SET("root writes as the user it runs for")
  if (!root) {
    setenv("SUDO_UID", "0", 1);
    GWUmountFlagInvokingUser(&uid, &gid);
    PASS(uid == getuid() && gid == getgid(), "only root believes SUDO_UID");
    unsetenv("SUDO_UID");
  }
  else {
    unsetenv("SUDO_UID");
    unsetenv("SUDO_GID");
    unsetenv("PKEXEC_UID");
    unsetenv("DOAS_USER");
    GWUmountFlagInvokingUser(&uid, &gid);
    PASS(uid == 0, "root on its own writes as root");
    setenv("PKEXEC_UID", "65534", 1);
    GWUmountFlagInvokingUser(&uid, &gid);
    PASS(uid == 65534, "pkexec's user");
    unsetenv("PKEXEC_UID");
    setenv("SUDO_UID", "65534", 1);
    setenv("SUDO_GID", "65533", 1);
    GWUmountFlagInvokingUser(&uid, &gid);
    PASS(uid == 65534 && gid == 65533, "sudo's user and group");
    setenv("SUDO_UID", "65534x", 1);
    GWUmountFlagInvokingUser(&uid, &gid);
    PASS(uid == 0, "a malformed SUDO_UID is ignored");

    setenv("SUDO_UID", "65534", 1);
    PASS(GWUmountFlagRecord(flag, "/media/disk") == GWUmountFlagWritten,
         "the note is written for sudo's user");
    /* Only the owner: on the BSDs a new file takes the group of its
     * directory, whoever creates it. */
    PASS(stat(flag, &st) == 0 && st.st_uid == 65534, "as sudo's user, not as root");
    unlink(flag);

    writeFile(victim, Victim);
    symlink(victim, flag);
    PASS(GWUmountFlagWriteAsUser(flag, "/media/disk", 65534, 65533, now) == GWUmountFlagRefused,
         "the user does not write through a planted link either");
    PASS_EQUAL(contentsOf(victim), @(Victim), "the file the link points to is unchanged");
    PASS(GWUmountFlagRecord(flag, "/media/disk") == GWUmountFlagWritten,
         "root removes the planted link and writes a note of its own");
    PASS_EQUAL(contentsOf(victim), @(Victim), "still without touching the linked file");
    PASS(lstat(flag, &st) == 0 && S_ISREG(st.st_mode) && st.st_uid == 65534,
         "the note is a regular file of sudo's user");
    unsetenv("SUDO_UID");
    unsetenv("SUDO_GID");
    unlink(flag);
    unlink(victim);
  }
  END_SET("root writes as the user it runs for")

  START_SET("only the empty directory of the volume is removed")
  pathIn(path, "media");
  mkdir(path, 0755);
  pathIn(path, "media/disk");
  mkdir(path, 0755);
  PASS(GWUmountRemoveMountPointDirectory(path) && lstat(path, &st) != 0,
       "an empty directory that is no mount point is removed");

  mkdir(path, 0755);
  pathIn(other, "media/disk/file");
  writeFile(other, "x");
  PASS(!GWUmountRemoveMountPointDirectory(path) && lstat(path, &st) == 0,
       "a directory with something in it stays");
  unlink(other);

  pathIn(other, "elsewhere");
  mkdir(other, 0755);
  pathIn(other, "elsewhere/disk");
  mkdir(other, 0755);
  pathIn(path, "link");
  pathIn(other, "elsewhere");
  symlink(other, path);
  pathIn(path, "link/disk");
  PASS(!GWUmountRemoveMountPointDirectory(path), "a path through a symbolic link is refused");
  pathIn(other, "elsewhere/disk");
  PASS(lstat(other, &st) == 0 && S_ISDIR(st.st_mode), "the directory it leads to stays");

  pathIn(path, "media/disk");
  rmdir(path);
  pathIn(other, "elsewhere/disk");
  symlink(other, path);
  PASS(!GWUmountRemoveMountPointDirectory(path) && lstat(other, &st) == 0,
       "a symbolic link in place of the mount point is not followed");
  unlink(path);

  pathIn(path, "media/../elsewhere/disk");
  PASS(!GWUmountRemoveMountPointDirectory(path) && lstat(other, &st) == 0,
       "a path with .. in it is refused");
  PASS(GWUmountOpenParentNoFollow("/mnt", path, sizeof(path)) < 0 &&
           GWUmountOpenParentNoFollow("/", path, sizeof(path)) < 0,
       "a directory right under the root, such as /mnt, is never removed");
  PASS(!GWUmountIsListedMountPoint(other), "a plain directory is no mount point");
  END_SET("only the empty directory of the volume is removed")

  [[NSFileManager defaultManager] removeFileAtPath:[NSString stringWithUTF8String:dir] handler:nil];
  [arp release];
  return 0;
}
