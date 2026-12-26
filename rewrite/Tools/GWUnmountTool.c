/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The eject and umount commands of the system, wrapped so that the desktop
 * knows the user asked for the unmount (S-DESK-043): the paths named on
 * the command line are written to the announcement file, then the system's
 * own command runs with the same arguments and its exit status is
 * returned.  Installed ahead of the system's directories on the search
 * path, under the system command's name; which one it wraps is taken from
 * the name it was started by.
 *
 * The file lies in the shared temporary folder, so it is always written
 * with the rights of the user who asked, also under sudo or doas: a
 * program running as root that writes a fixed name there could be pointed
 * at any file through a link.  For the same reason a link, a file with
 * other names or one of another owner is never written to. */

#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <limits.h>
#include <pwd.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

/* Read by the application's volume watcher (GWUnmountAnnouncementFile). */
static const char *const AnnouncementFile = "/tmp/.gw-umount-flag";

/* Where the system keeps its own commands; never this tool's directory. */
static const char *const SystemDirectories[] = { "/sbin", "/bin", "/usr/sbin", "/usr/bin", NULL };

static const char *baseName(const char *path)
{
  const char *slash = strrchr(path, '/');
  return slash != NULL ? slash + 1 : path;
}

static int findSystemCommand(const char *name, char *path, size_t size)
{
  int i;

  for (i = 0; SystemDirectories[i] != NULL; i++) {
    snprintf(path, size, "%s/%s", SystemDirectories[i], name);
    if (access(path, X_OK) == 0) {
      return 1;
    }
  }
  return 0;
}

/* The user who asked: the one sudo, doas or pkexec ran us for, else the
 * real user. */
static uid_t askingUser(void)
{
  const char *value;
  struct passwd *account;

  if ((value = getenv("SUDO_UID")) != NULL || (value = getenv("PKEXEC_UID")) != NULL) {
    return (uid_t)strtoul(value, NULL, 10);
  }
  if ((value = getenv("DOAS_USER")) != NULL && (account = getpwnam(value)) != NULL) {
    return account->pw_uid;
  }
  return getuid();
}

/* Writes the paths with the rights of the current effective user. */
static void writeAnnouncement(char **paths, int count)
{
  struct stat info;
  int i;
  int fd = open(AnnouncementFile, O_WRONLY | O_CREAT | O_NOFOLLOW | O_NONBLOCK, 0644);

  if (fd < 0) {
    return;
  }
  if (fstat(fd, &info) == 0 && S_ISREG(info.st_mode) && info.st_nlink == 1 &&
      info.st_uid == geteuid() && ftruncate(fd, 0) == 0) {
    for (i = 0; i < count; i++) {
      if (write(fd, paths[i], strlen(paths[i])) < 0 || write(fd, "\n", 1) < 0) {
        break;
      }
    }
  }
  close(fd);
}

/* Runs work as the asking user: in a child that gives up root first. */
static void asAskingUser(void (*work)(char **, int), char **paths, int count)
{
  uid_t user = askingUser();
  struct passwd *account;
  pid_t child;

  if (geteuid() != 0 || user == 0) {
    work(paths, count);
    return;
  }
  account = getpwuid(user);
  child = fork();
  if (child == 0) {
    if (account == NULL || setgroups(0, NULL) != 0 || setgid(account->pw_gid) != 0 ||
        setuid(user) != 0) {
      _exit(1);
    }
    work(paths, count);
    _exit(0);
  }
  if (child > 0) {
    while (waitpid(child, NULL, 0) < 0 && errno == EINTR) {
    }
  }
}

static void removeAnnouncement(char **paths, int count)
{
  struct stat info;

  if (lstat(AnnouncementFile, &info) == 0 && info.st_uid == geteuid()) {
    unlink(AnnouncementFile);
  }
}

int main(int argc, char **argv)
{
  const char *name = baseName(argv[0] != NULL ? argv[0] : "umount");
  char command[PATH_MAX];
  char **paths = calloc((size_t)argc + 1, sizeof(char *));
  int count = 0, status = 0, i;
  pid_t child;

  if (strcmp(name, "eject") != 0) {
    name = "umount";
  }
  if (!findSystemCommand(name, command, sizeof(command))) {
    fprintf(stderr, "%s: the system has no %s command\n", name, name);
    return 127;
  }
  /* Options and their values are not paths; a relative path is taken from
   * the current folder, as the system's command takes it. */
  for (i = 1; i < argc && paths != NULL; i++) {
    char resolved[PATH_MAX];
    if (argv[i][0] == '-') {
      continue;
    }
    if (realpath(argv[i], resolved) != NULL) {
      paths[count++] = strdup(resolved);
    }
    else if (argv[i][0] == '/') {
      paths[count++] = argv[i];
    }
  }
  if (count > 0) {
    asAskingUser(writeAnnouncement, paths, count);
  }
  child = fork();
  if (child == 0) {
    argv[0] = command;
    execv(command, argv);
    fprintf(stderr, "%s: cannot run %s: %s\n", name, command, strerror(errno));
    _exit(127);
  }
  if (child < 0) {
    fprintf(stderr, "%s: cannot run %s: %s\n", name, command, strerror(errno));
    return 127;
  }
  while (waitpid(child, &status, 0) < 0) {
    if (errno != EINTR) {
      return 127;
    }
  }
  /* A failed unmount was not one: a real removal soon after must alert. */
  if (count > 0 && !(WIFEXITED(status) && WEXITSTATUS(status) == 0)) {
    asAskingUser(removeAnnouncement, paths, count);
  }
  if (WIFSIGNALED(status)) {
    return 128 + WTERMSIG(status);
  }
  return WEXITSTATUS(status);
}
