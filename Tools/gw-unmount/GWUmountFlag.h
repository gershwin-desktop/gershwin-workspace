/*
 * GWUmountFlag.h - the note that an unmount was asked for on purpose.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 *
 * The umount and eject wrappers list the mount point they are about to
 * unmount in GWUmountFlagPath, one path per line, so the desktop does not
 * report the volume as removed unexpectedly. The wrappers usually run as
 * root through sudo, pkexec or doas, and the file lives in the shared /tmp,
 * where any user can put a symbolic link or a hard link to some other file
 * under that name. So the file is written with the rights of the user who
 * invoked the wrapper, never through a link, and only into a regular file
 * that user owns; the desktop reads it only when its own user or root
 * wrote it. A note is good for GWUmountFlagMaxAge seconds after the file
 * was last written.
 *
 * Shared by the wrappers in this directory and by Workspace. Plain C. The
 * writer runs in a child of a process that may have threads, so it calls
 * only functions that are safe there.
 */

#ifndef GW_UMOUNT_FLAG_H
#define GW_UMOUNT_FLAG_H

#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <pwd.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define GWUmountFlagPath "/tmp/.gw-umount-flag"
#define GWUmountFlagMaxAge 30
/* Far more than any real list of mount points; a bigger file is not ours. */
#define GWUmountFlagMaxSize 65536

enum {
  GWUmountFlagWritten = 0,
  /* Something is at the path that is not a regular file of the writer's
   * own with a single name; it is left as it is. */
  GWUmountFlagRefused = 1,
  GWUmountFlagFailed = 2
};

/* Whether a file last changed at "mtime" still holds a note at "now". A
 * time a little in the future is allowed for clocks set back. */
static inline int GWUmountFlagIsFresh(time_t mtime, time_t now)
{
  return mtime <= now + 2 && now - mtime < GWUmountFlagMaxAge;
}

static inline int GWUmountFlagWriteAll(int fd, const char *bytes, size_t length)
{
  while (length > 0) {
    ssize_t written = write(fd, bytes, length);
    if (written < 0) {
      if (errno == EINTR) {
        continue;
      }
      return -1;
    }
    bytes += written;
    length -= (size_t)written;
  }
  return 0;
}

/* Adds "mountPath" to the flag file at "flagPath" with the rights the
 * process has now. A fresh file gets the path appended, so several
 * unmounts in a row are all noted; a stale one is emptied first. */
static inline int GWUmountFlagWrite(const char *flagPath, const char *mountPath, time_t now)
{
  struct stat st;
  int fd;
  int result;

  /* A line break in the path would make it two entries. */
  if (mountPath[0] != '/' || strchr(mountPath, '\n') != NULL) {
    return GWUmountFlagFailed;
  }

  /* O_NOFOLLOW: a symbolic link at the path is never followed. No O_TRUNC:
   * nothing changes before the file is known to be ours. O_NONBLOCK: a FIFO
   * put there cannot stall the open. */
  fd = open(flagPath, O_WRONLY | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0644);
  if (fd < 0) {
    return (lstat(flagPath, &st) == 0) ? GWUmountFlagRefused : GWUmountFlagFailed;
  }
  /* A second name means the file is someone else's file linked here. */
  if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_nlink != 1 || st.st_uid != geteuid()) {
    close(fd);
    return GWUmountFlagRefused;
  }

  result = GWUmountFlagFailed;
  if (GWUmountFlagIsFresh(st.st_mtime, now) && st.st_size <= GWUmountFlagMaxSize) {
    if (lseek(fd, 0, SEEK_END) < 0) {
      close(fd);
      return GWUmountFlagFailed;
    }
  }
  else if (ftruncate(fd, 0) != 0) {
    close(fd);
    return GWUmountFlagFailed;
  }
  /* Readable by the desktop of any user, also when root wrote it. */
  if (fchmod(fd, 0644) == 0 && GWUmountFlagWriteAll(fd, mountPath, strlen(mountPath)) == 0 &&
      GWUmountFlagWriteAll(fd, "\n", 1) == 0) {
    result = GWUmountFlagWritten;
  }
  if (close(fd) != 0) {
    result = GWUmountFlagFailed;
  }
  return result;
}

/* Parses a decimal user or group ID; 0 when "text" is not one. */
static inline int GWUmountFlagParseID(const char *text, unsigned long *value)
{
  char *end = NULL;

  if (text == NULL || text[0] < '0' || text[0] > '9') {
    return 0;
  }
  errno = 0;
  *value = strtoul(text, &end, 10);
  return errno == 0 && end != NULL && *end == '\0';
}

/* The user who asked for the unmount: the one sudo, pkexec or doas ran the
 * wrapper for, otherwise the real user. Those variables are only believed
 * when the real user is root, as only then did a privileged program run us;
 * anyone else can set them to anything. */
static inline void GWUmountFlagInvokingUser(uid_t *uid, gid_t *gid)
{
  unsigned long value;
  struct passwd *account = NULL;

  *uid = getuid();
  *gid = getgid();
  if (*uid != 0) {
    return;
  }

  if (GWUmountFlagParseID(getenv("SUDO_UID"), &value)) {
    *uid = (uid_t)value;
    if (GWUmountFlagParseID(getenv("SUDO_GID"), &value)) {
      *gid = (gid_t)value;
      return;
    }
    account = getpwuid(*uid);
  }
  else if (GWUmountFlagParseID(getenv("PKEXEC_UID"), &value)) {
    *uid = (uid_t)value;
    account = getpwuid(*uid);
  }
  else if (getenv("DOAS_USER") != NULL && getenv("DOAS_USER")[0] != '\0') {
    account = getpwnam(getenv("DOAS_USER"));
    if (account == NULL) {
      return;
    }
    *uid = account->pw_uid;
  }
  else {
    return;
  }
  /* Without a group of its own the user gets none of root's. */
  *gid = (account != NULL) ? account->pw_gid : (gid_t)65534;
}

/* GWUmountFlagWrite as user "uid" and group "gid". A root process writes
 * from a child that has given up root for good; anyone else can only write
 * as themselves. */
static inline int GWUmountFlagWriteAsUser(const char *flagPath, const char *mountPath, uid_t uid,
                                          gid_t gid, time_t now)
{
  pid_t pid;
  int status;

  if (geteuid() == uid) {
    return GWUmountFlagWrite(flagPath, mountPath, now);
  }
  if (geteuid() != 0) {
    return GWUmountFlagFailed;
  }

  pid = fork();
  if (pid < 0) {
    return GWUmountFlagFailed;
  }
  if (pid == 0) {
    if (setgroups(1, &gid) != 0 || setgid(gid) != 0 || setuid(uid) != 0 || getuid() != uid ||
        geteuid() != uid || getegid() != gid) {
      _exit(GWUmountFlagFailed);
    }
    _exit(GWUmountFlagWrite(flagPath, mountPath, now));
  }
  while (waitpid(pid, &status, 0) < 0) {
    if (errno != EINTR) {
      return GWUmountFlagFailed;
    }
  }
  return WIFEXITED(status) ? WEXITSTATUS(status) : GWUmountFlagFailed;
}

/* Notes "mountPath" for the desktop of the user who invoked the wrapper. */
static inline int GWUmountFlagRecord(const char *flagPath, const char *mountPath)
{
  uid_t uid;
  gid_t gid;
  int result;

  GWUmountFlagInvokingUser(&uid, &gid);
  result = GWUmountFlagWriteAsUser(flagPath, mountPath, uid, gid, time(NULL));
  /* A file another user left there, say root without sudo, would block
   * every later note, and nobody but root can remove it from the sticky
   * /tmp. unlink() removes only the name, never what a link points to. */
  if (result == GWUmountFlagRefused && geteuid() == 0 && unlink(flagPath) == 0) {
    result = GWUmountFlagWriteAsUser(flagPath, mountPath, uid, gid, time(NULL));
  }
  return result;
}

/* The fresh contents of the flag file, if user "sessionUid" or root wrote
 * it; NULL otherwise. The caller frees the result. */
static inline char *GWUmountFlagRead(const char *flagPath, uid_t sessionUid, time_t now)
{
  struct stat st;
  char *contents;
  size_t length = 0;
  int fd;

  fd = open(flagPath, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
  if (fd < 0) {
    return NULL;
  }
  if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_nlink != 1 ||
      (st.st_uid != sessionUid && st.st_uid != 0) || st.st_size > GWUmountFlagMaxSize ||
      !GWUmountFlagIsFresh(st.st_mtime, now)) {
    close(fd);
    return NULL;
  }
  contents = malloc((size_t)st.st_size + 1);
  if (contents == NULL) {
    close(fd);
    return NULL;
  }
  while (length < (size_t)st.st_size) {
    ssize_t got = read(fd, contents + length, (size_t)st.st_size - length);
    if (got < 0 && errno == EINTR) {
      continue;
    }
    if (got <= 0) {
      break;
    }
    length += (size_t)got;
  }
  close(fd);
  contents[length] = '\0';
  return contents;
}

/* Whether "contents" of a flag file has "mountPath" on a line of its own. */
static inline int GWUmountFlagListsPath(const char *contents, const char *mountPath)
{
  size_t pathLength = strlen(mountPath);
  const char *line = contents;

  if (pathLength == 0) {
    return 0;
  }
  while (line != NULL && *line != '\0') {
    const char *end = strchr(line, '\n');
    size_t lineLength = (end != NULL) ? (size_t)(end - line) : strlen(line);

    if (lineLength == pathLength && strncmp(line, mountPath, pathLength) == 0) {
      return 1;
    }
    line = (end != NULL) ? end + 1 : NULL;
  }
  return 0;
}

#endif
