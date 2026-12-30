/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#if defined(__linux__)
/* copy_file_range and the fd-based attribute calls are GNU extensions. */
#define _GNU_SOURCE 1
#endif

#import "GWFileCopier.h"
#import "GSAppleDouble.h"
#import "GSFileMetadata.h"
#import "GWDestination.h"
#import "GWExtendedAttributes.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>
#if defined(__linux__)
#include <linux/fs.h>
#include <sys/ioctl.h>
#include <sys/xattr.h>
#elif defined(__FreeBSD__)
#include <sys/acl.h>
#include <sys/extattr.h>
#elif defined(__NetBSD__)
#include <sys/extattr.h>
#endif

/* Where the next data or the next hole of a file begins.  A system
 * without SEEK_DATA and SEEK_HOLE (NetBSD) is asked for the bytes instead:
 * a stretch of zeros counts as a hole, which the copy then leaves out. */
#if defined(SEEK_HOLE)
#define GWSeekData(fd, offset) lseek((fd), (offset), SEEK_DATA)
#define GWSeekHole(fd, offset) lseek((fd), (offset), SEEK_HOLE)
#else
static off_t SeekByContent(int fd, off_t offset, BOOL data)
{
  enum { Unit = 4096, Units = 16 };
  static const char zeros[Unit];
  char block[Unit * Units];
  off_t at = offset - offset % Unit;
  for (;;) {
    ssize_t got = pread(fd, block, sizeof(block), at);
    if (got < 0) {
      if (errno == EINTR) {
        continue;
      }
      return -1;
    }
    if (got == 0) {
      /* The end: no data from here on, and a hole that the size makes. */
      if (data) {
        errno = ENXIO;
        return -1;
      }
      return MAX(at, offset);
    }
    for (ssize_t unit = 0; unit < got; unit += Unit) {
      size_t length = (size_t)MIN((ssize_t)Unit, got - unit);
      BOOL isData = memcmp(block + unit, zeros, length) != 0;
      if (isData == data && at + unit + (off_t)length > offset) {
        return MAX(at + unit, offset);
      }
    }
    at += got;
  }
}
#define GWSeekData(fd, offset) SeekByContent((fd), (offset), YES)
#define GWSeekHole(fd, offset) SeekByContent((fd), (offset), NO)
#endif

#if defined(__NetBSD__)
/* NetBSD has no chflagsat.  Every call here names a path from the working
 * directory and does not follow a link, which is lchflags. */
static int GWChflagsNoFollow(const char *path, unsigned long flags)
{
  return lchflags(path, flags);
}
#define chflagsat(fd, path, flags, atflag) GWChflagsNoFollow((path), (flags))
#endif

#if defined(__linux__)
#define GW_ATIME(st) ((st).st_atim)
#define GW_MTIME(st) ((st).st_mtim)
#else
#define GW_ATIME(st) ((st).st_atimespec)
#define GW_MTIME(st) ((st).st_mtimespec)
#endif

/* One write window.  Small enough that Stop is honoured promptly and
 * progress moves smoothly, big enough to keep the disk busy. */
static const size_t GWCopyChunk = 1 << 20;

NSError *GWPOSIXError(int code, NSString *path)
{
  NSMutableDictionary *info = [NSMutableDictionary dictionary];
  [info setObject:[NSString stringWithUTF8String:strerror(code)] forKey:NSLocalizedDescriptionKey];
  if (path != nil) {
    [info setObject:path forKey:NSFilePathErrorKey];
  }
  return [NSError errorWithDomain:NSPOSIXErrorDomain code:code userInfo:info];
}

static BOOL Fail(NSError **error, int code, NSString *path)
{
  if (error != NULL) {
    *error = GWPOSIXError(code, path);
  }
  return NO;
}

NSString *GWSidecarPath(NSString *path)
{
  NSString *name = [path lastPathComponent];
  return [[path stringByDeletingLastPathComponent]
      stringByAppendingPathComponent:[@"._" stringByAppendingString:name]];
}

BOOL GWDeviceOfPath(NSString *path, unsigned long long *device)
{
  struct stat st;
  if (lstat([path fileSystemRepresentation], &st) != 0) {
    return NO;
  }
  *device = (unsigned long long)st.st_dev;
  return YES;
}

/* GWCopyExtendedAttributes; *listed is what the source said it has (the
 * size of its list of names, negative where it could not be asked), -2
 * where the platform is not asked this way. */
static BOOL CopyAttributes(int fromFD, int toFD, long *listed);

BOOL GWCopyExtendedAttributes(int fromFD, int toFD)
{
  long listed;
  return CopyAttributes(fromFD, toFD, &listed);
}

static BOOL CopyAttributes(int fromFD, int toFD, long *listed)
{
  *listed = -2;
#if defined(__linux__)
  ssize_t size = flistxattr(fromFD, NULL, 0);
  *listed = size < 0 ? -1 : (long)size;
  if (size < 0) {
    /* No attribute support on the source is nothing to carry. */
    return errno == ENOTSUP;
  }
  if (size == 0) {
    return YES;
  }
  NSMutableData *names = [NSMutableData dataWithLength:(NSUInteger)size];
  size = flistxattr(fromFD, [names mutableBytes], (size_t)size);
  if (size < 0) {
    return NO;
  }
  const char *cursor = [names bytes];
  const char *end = cursor + size;
  BOOL ok = YES;
  for (; cursor < end; cursor += strlen(cursor) + 1) {
    /* Only user data travels; system and security names are the system's. */
    if (strncmp(cursor, "user.", 5) != 0) {
      continue;
    }
    ssize_t length = fgetxattr(fromFD, cursor, NULL, 0);
    if (length < 0) {
      ok = NO;
      continue;
    }
    NSMutableData *value = [NSMutableData dataWithLength:(NSUInteger)length];
    length = fgetxattr(fromFD, cursor, [value mutableBytes], (size_t)length);
    if (length < 0 || GWXattrSetOnDescriptor(toFD, cursor, [value bytes], (size_t)length) != 0) {
      ok = NO;
    }
  }
  return ok;
#elif defined(__FreeBSD__) || defined(__NetBSD__)
  ssize_t size = extattr_list_fd(fromFD, EXTATTR_NAMESPACE_USER, NULL, 0);
  if (size < 0) {
    return errno == EOPNOTSUPP;
  }
  if (size == 0) {
    return YES;
  }
  NSMutableData *names = [NSMutableData dataWithLength:(NSUInteger)size];
  size = extattr_list_fd(fromFD, EXTATTR_NAMESPACE_USER, [names mutableBytes], (size_t)size);
  if (size < 0) {
    return NO;
  }
  /* Each name is a length byte followed by that many bytes, no NUL. */
  const unsigned char *cursor = [names bytes];
  const unsigned char *end = cursor + size;
  BOOL ok = YES;
  while (cursor < end) {
    size_t length = *cursor;
    char name[256];
    memcpy(name, cursor + 1, length);
    name[length] = '\0';
    cursor += 1 + length;
    ssize_t valueLength = extattr_get_fd(fromFD, EXTATTR_NAMESPACE_USER, name, NULL, 0);
    if (valueLength < 0) {
      ok = NO;
      continue;
    }
    NSMutableData *value = [NSMutableData dataWithLength:(NSUInteger)valueLength];
    valueLength = extattr_get_fd(fromFD, EXTATTR_NAMESPACE_USER, name, [value mutableBytes],
                                 (size_t)valueLength);
    char key[262];
#if defined(__NetBSD__)
    /* NetBSD keeps the whole name; one without "user." is not ours. */
    if (strncmp(name, "user.", 5) != 0) {
      continue;
    }
    snprintf(key, sizeof(key), "%s", name);
#else
    snprintf(key, sizeof(key), "user.%s", name);
#endif
    if (valueLength < 0 ||
        GWXattrSetOnDescriptor(toFD, key, [value bytes], (size_t)valueLength) != 0) {
      ok = NO;
    }
  }
  return ok;
#else
  /* OpenBSD and others have no extended attributes. */
  (void)fromFD;
  (void)toFD;
  return YES;
#endif
}

/* Copies the access control lists of one open file to another, and as
 * the superuser what only the superuser may set (file capabilities and
 * trusted attributes on Linux), after owner and permissions, which would
 * change or drop them (S-OPS-318).  A destination without such lists does
 * without, as it does without permissions it cannot hold. */
static void CopyAccessLists(int fromFD, int toFD, BOOL folder)
{
#if defined(__linux__)
  ssize_t size = flistxattr(fromFD, NULL, 0);
  if (size <= 0) {
    return;
  }
  NSMutableData *names = [NSMutableData dataWithLength:(NSUInteger)size];
  size = flistxattr(fromFD, [names mutableBytes], (size_t)size);
  const char *cursor = [names bytes];
  const char *end = cursor + (size > 0 ? size : 0);
  BOOL superuser = geteuid() == 0;
  for (; cursor < end; cursor += strlen(cursor) + 1) {
    /* The lists are kept as attributes of the system namespace. */
    BOOL list = strcmp(cursor, "system.posix_acl_access") == 0 ||
                (folder && strcmp(cursor, "system.posix_acl_default") == 0);
    BOOL privileged = superuser && (strncmp(cursor, "trusted.", 8) == 0 ||
                                    strcmp(cursor, "security.capability") == 0);
    if (!list && !privileged) {
      continue;
    }
    ssize_t length = fgetxattr(fromFD, cursor, NULL, 0);
    if (length < 0) {
      continue;
    }
    NSMutableData *value = [NSMutableData dataWithLength:(NSUInteger)length];
    length = fgetxattr(fromFD, cursor, [value mutableBytes], (size_t)length);
    if (length >= 0) {
      (void)fsetxattr(toFD, cursor, [value bytes], (size_t)length, 0);
    }
  }
#elif defined(__FreeBSD__)
  /* A volume keeps either NFSv4 lists or POSIX ones, which folders add a
   * default list to; a list the destination cannot keep is not converted. */
  acl_type_t types[2] = { ACL_TYPE_NFS4, ACL_TYPE_NFS4 };
  int count = 0;
  if (fpathconf(fromFD, _PC_ACL_NFS4) > 0) {
    count = 1;
  }
  else if (fpathconf(fromFD, _PC_ACL_EXTENDED) > 0) {
    types[0] = ACL_TYPE_ACCESS;
    types[1] = ACL_TYPE_DEFAULT;
    count = folder ? 2 : 1;
  }
  for (int i = 0; i < count; i++) {
    acl_t acl = acl_get_fd_np(fromFD, types[i]);
    if (acl == NULL) {
      continue;
    }
    /* A list that says only what the permission bits say is left out. */
    int trivial = 0;
    acl_entry_t entry;
    BOOL empty = acl_get_entry(acl, ACL_FIRST_ENTRY, &entry) != 1;
    BOOL plain = types[i] != ACL_TYPE_DEFAULT && acl_is_trivial_np(acl, &trivial) == 0 && trivial;
    if (!empty && !plain) {
      (void)acl_set_fd_np(toFD, acl, types[i]);
    }
    acl_free(acl);
  }
#else
  /* OpenBSD has no access control lists. */
  (void)fromFD;
  (void)toFD;
  (void)folder;
#endif
}

/* File flags (S-OPS-319).  On Linux every owner may set nodump, noatime and
 * the sync flags; immutable and append-only need the superuser.  On the
 * BSDs the user flags are the owner's and the system flags the
 * superuser's, and the archive flag is the file system's own. */
#if defined(__linux__)
static const int GWOwnerFlags = FS_NODUMP_FL | FS_NOATIME_FL | FS_SYNC_FL | FS_DIRSYNC_FL;
static const unsigned long GWLockFlags = FS_IMMUTABLE_FL | FS_APPEND_FL;
#elif defined(UF_SETTABLE)
static const unsigned long GWLockFlags = UF_IMMUTABLE | UF_APPEND | SF_IMMUTABLE | SF_APPEND
#if defined(UF_NOUNLINK)
                                         | UF_NOUNLINK | SF_NOUNLINK
#endif
    ;

static unsigned long CopiedFlags(const struct stat *st)
{
  unsigned long flags = st->st_flags;
#if defined(UF_ARCHIVE)
  flags &= ~(unsigned long)UF_ARCHIVE;
#endif
  return geteuid() == 0 ? flags : flags & UF_SETTABLE;
}
#endif

/* Gives toFD the flags of the source.  Called last, as an immutable or
 * append-only item takes no further change. */
static void CopyFlags(int fromFD, int toFD, const struct stat *st)
{
#if defined(__linux__)
  (void)st;
  int from = 0;
  int to = 0;
  if (ioctl(fromFD, FS_IOC_GETFLAGS, &from) != 0 || ioctl(toFD, FS_IOC_GETFLAGS, &to) != 0) {
    return;
  }
  int mask = GWOwnerFlags | (geteuid() == 0 ? (int)GWLockFlags : 0);
  int wanted = (to & ~mask) | (from & mask);
  if (wanted != to) {
    (void)ioctl(toFD, FS_IOC_SETFLAGS, &wanted);
  }
#elif defined(UF_SETTABLE)
  (void)fromFD;
  if (CopiedFlags(st) != 0) {
    (void)fchflags(toFD, CopiedFlags(st));
  }
#else
  (void)fromFD;
  (void)toFD;
  (void)st;
#endif
}

#if defined(__linux__)
/* The flags of a file or folder, which are reached through an open
 * descriptor; NO for anything else, which is never opened. */
static BOOL LinuxFlags(const char *path, int *descriptor, unsigned long *flags)
{
  struct stat st;
  if (lstat(path, &st) != 0 || !(S_ISREG(st.st_mode) || S_ISDIR(st.st_mode))) {
    return NO;
  }
  int fd = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW);
  int value = 0;
  if (fd < 0 || ioctl(fd, FS_IOC_GETFLAGS, &value) != 0) {
    if (fd >= 0) {
      close(fd);
    }
    return NO;
  }
  *descriptor = fd;
  *flags = (unsigned long)(unsigned int)value;
  return YES;
}
#endif

static unsigned long UnlockItem(const char *path)
{
#if defined(__linux__)
  int fd = -1;
  unsigned long flags = 0;
  if (!LinuxFlags(path, &fd, &flags)) {
    return 0;
  }
  int cleared = (int)(flags & ~GWLockFlags);
  BOOL unlocked = (flags & GWLockFlags) != 0 && ioctl(fd, FS_IOC_SETFLAGS, &cleared) == 0;
  close(fd);
  return unlocked ? flags : 0;
#elif defined(UF_SETTABLE)
  struct stat st;
  if (lstat(path, &st) != 0 || (st.st_flags & GWLockFlags) == 0) {
    return 0;
  }
  return chflagsat(AT_FDCWD, path, st.st_flags & ~GWLockFlags, AT_SYMLINK_NOFOLLOW) == 0
             ? st.st_flags
             : 0;
#else
  (void)path;
  return 0;
#endif
}

unsigned long GWUnlockItem(NSString *path)
{
  return UnlockItem([path fileSystemRepresentation]);
}

void GWRelockItem(NSString *path, unsigned long flags)
{
  if (flags == 0) {
    return;
  }
#if defined(__linux__)
  int fd = -1;
  unsigned long current = 0;
  if (LinuxFlags([path fileSystemRepresentation], &fd, &current)) {
    int value = (int)flags;
    (void)ioctl(fd, FS_IOC_SETFLAGS, &value);
    close(fd);
  }
#elif defined(UF_SETTABLE)
  (void)chflagsat(AT_FDCWD, [path fileSystemRepresentation], flags, AT_SYMLINK_NOFOLLOW);
#endif
}

/* Gives fd the owner, permissions and dates of st.  The owner goes first so
 * a set-user-ID file never exists while owned by someone else (S-OPS-303). */
static void ApplyMetadata(int fd, const struct stat *st)
{
  if (fchown(fd, st->st_uid, st->st_gid) != 0) {
    /* Only the superuser may give files away; the copy is then the user's. */
    (void)fchown(fd, (uid_t)-1, st->st_gid);
  }
  (void)fchmod(fd, st->st_mode & 07777);
  struct timespec times[2] = { GW_ATIME(*st), GW_MTIME(*st) };
  (void)futimens(fd, times);
}

/* The same for a link, FIFO or device, which are never opened: a device
 * may act on being opened, and a link would be followed.  Linux cannot
 * change the permissions of a link itself; its links have none. */
static void ApplyMetadataAtPath(const char *path, const struct stat *st)
{
  if (lchown(path, st->st_uid, st->st_gid) != 0) {
    (void)lchown(path, (uid_t)-1, st->st_gid);
  }
  if (!S_ISLNK(st->st_mode)) {
    (void)fchmodat(AT_FDCWD, path, st->st_mode & 07777, 0);
  }
#if !defined(__linux__)
  else {
    (void)fchmodat(AT_FDCWD, path, st->st_mode & 07777, AT_SYMLINK_NOFOLLOW);
  }
#endif
  struct timespec times[2] = { GW_ATIME(*st), GW_MTIME(*st) };
  (void)utimensat(AT_FDCWD, path, times, AT_SYMLINK_NOFOLLOW);
#if defined(UF_SETTABLE)
  if (CopiedFlags(st) != 0) {
    (void)chflagsat(AT_FDCWD, path, CopiedFlags(st), AT_SYMLINK_NOFOLLOW);
  }
#endif
}

/* The plain loop: every system has it.  Copies limit bytes or up to the
 * end of the file, from and to the descriptors' offsets. */
static int CopyPlain(int in, int out, unsigned long long limit, GWStopCheck stop,
                     GWBytesProgress progress, char *buffer, size_t chunk)
{
  for (;;) {
    if (stop != nil && stop()) {
      return ECANCELED;
    }
    if (limit == 0) {
      return 0;
    }
    ssize_t got = read(in, buffer, (size_t)MIN((unsigned long long)chunk, limit));
    if (got < 0) {
      if (errno == EINTR) {
        continue;
      }
      return errno;
    }
    if (got == 0) {
      return 0;
    }
    ssize_t done = 0;
    while (done < got) {
      ssize_t put = write(out, buffer + done, (size_t)(got - done));
      if (put < 0) {
        if (errno == EINTR) {
          continue;
        }
        return errno;
      }
      done += put;
    }
    limit -= (unsigned long long)got;
    if (progress != nil) {
      progress((unsigned long long)got);
    }
  }
}

#if defined(__linux__)
/* The kernel copies between files without the data passing through here.
 * Returns -1 when the kernel cannot copy between these two files at all,
 * so the caller uses the plain loop (S-OPS-305). */
static int CopyInKernel(int in, int out, unsigned long long limit, GWStopCheck stop,
                        GWBytesProgress progress, size_t chunk)
{
  BOOL first = YES;
  for (;;) {
    if (stop != nil && stop()) {
      return ECANCELED;
    }
    if (limit == 0) {
      return 0;
    }
    ssize_t got =
        copy_file_range(in, NULL, out, NULL, (size_t)MIN((unsigned long long)chunk, limit), 0);
    if (got < 0) {
      if (errno == EINTR) {
        continue;
      }
      if (first && (errno == EXDEV || errno == EINVAL || errno == ENOSYS || errno == EOPNOTSUPP ||
                    errno == EBADF)) {
        return -1;
      }
      return errno;
    }
    first = NO;
    if (got == 0) {
      return 0;
    }
    limit -= (unsigned long long)got;
    if (progress != nil) {
      progress((unsigned long long)got);
    }
  }
}
#endif

double GWMonotonicNow(void)
{
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (double)ts.tv_sec + (double)ts.tv_nsec / 1e9;
}

const double GWSourceCleanAfterSeconds = 60.0;

BOOL GWSourceCacheMayBeDropped(double modified, double now)
{
  return now - modified > GWSourceCleanAfterSeconds;
}

/* Waits until the bytes of the range are on the device (S-OPS-307).  The
 * BSDs have no range flush and flush the whole file. */
static int FlushRange(int fd, unsigned long long offset, unsigned long long length)
{
#if defined(__linux__)
  if (sync_file_range(fd, (off_t)offset, (off_t)length,
                      SYNC_FILE_RANGE_WAIT_BEFORE | SYNC_FILE_RANGE_WRITE |
                          SYNC_FILE_RANGE_WAIT_AFTER) == 0) {
    return 0;
  }
  if (errno != EINVAL && errno != ENOSYS && errno != ESPIPE && errno != EOPNOTSUPP) {
    return errno;
  }
  return fdatasync(fd) == 0 ? 0 : errno;
#else
  (void)offset;
  (void)length;
  return fsync(fd) == 0 ? 0 : errno;
#endif
}

BOOL GWCopyFileData(NSString *source, NSString *destination, GWStopCheck stop,
                    GWBytesProgress progress, BOOL *attributesFailed, NSError **error)
{
  return GWCopyFileDataThrough(source, destination, stop, progress, nil, attributesFailed, error);
}

BOOL GWCopyFileDataThrough(NSString *source, NSString *destination, GWStopCheck stop,
                           GWBytesProgress progress, GWWriteThrough *writeThrough,
                           BOOL *attributesFailed, NSError **error)
{
  return GWCopyFileDataNoting(source, destination, stop, progress, writeThrough, attributesFailed,
                              NULL, error);
}

BOOL GWCopyFileDataNoting(NSString *source, NSString *destination, GWStopCheck stop,
                          GWBytesProgress progress, GWWriteThrough *writeThrough,
                          BOOL *attributesFailed, GWCopyFacts *facts, NSError **error)
{
  if (facts != NULL) {
    memset(facts, 0, sizeof(*facts));
  }
  if (attributesFailed != NULL) {
    *attributesFailed = NO;
  }
  /* Never follow a link put at the source since it was examined, and never
   * wait for a writer on a FIFO (S-OPS-304). */
  int in = open([source fileSystemRepresentation], O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
  if (in < 0) {
    return Fail(error, errno, source);
  }
  struct stat st;
  if (fstat(in, &st) != 0) {
    int code = errno;
    close(in);
    return Fail(error, code, source);
  }
  if (!S_ISREG(st.st_mode)) {
    close(in);
    return Fail(error, EINVAL, source);
  }
  int flags = fcntl(in, F_GETFL);
  if (flags >= 0) {
    (void)fcntl(in, F_SETFL, flags & ~O_NONBLOCK);
  }
  /* Exclusive and private: never an existing file or a link put there. */
  int out =
      open([destination fileSystemRepresentation], O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
  if (out < 0) {
    int code = errno;
    close(in);
    return Fail(error, code, destination);
  }

  /* Write-through (S-OPS-307): progress is held back until each window is
   * on the device; a file that never fills a window waits for the one
   * flush of the file system. */
  size_t chunk = GWCopyChunk;
  GWBytesProgress step = progress;
  GWStopCheck check = stop;
  __block unsigned long long written = 0;
  __block unsigned long long flushed = 0;
  __block int flushError = 0;
  if (writeThrough != nil) {
    chunk = (size_t)MIN((unsigned long long)GWCopyChunk, writeThrough.windowSize);
    step = ^(unsigned long long bytes) {
      written += bytes;
      if (written - flushed < writeThrough.windowSize || flushError != 0) {
        return;
      }
      double started = GWMonotonicNow();
      flushError = FlushRange(out, flushed, written - flushed);
      [writeThrough noteFlushOf:written - flushed seconds:GWMonotonicNow() - started];
      if (progress != nil) {
        progress(written - flushed);
      }
      flushed = written;
    };
    check = ^BOOL {
      return flushError != 0 || (stop != nil && stop());
    };
  }

  /* Fewer blocks than the size needs: the file has holes, and only its
   * data is copied so the holes stay holes (S-OPS-317).  Any other file is
   * copied up to its end, wherever that is by then. */
  BOOL sparse = (unsigned long long)st.st_blocks * 512 < (unsigned long long)st.st_size;
  unsigned long long size = (unsigned long long)st.st_size;
  unsigned long long offset = 0;
  char *buffer = NULL;
  int result = 0;
  for (;;) {
    unsigned long long length = ULLONG_MAX;
    if (sparse) {
      off_t data = GWSeekData(in, (off_t)offset);
      if (data < 0 && errno != ENXIO) {
        result = errno;
        break;
      }
      /* A hole is passed over; it counts as copied. */
      unsigned long long next = data < 0 ? size : MIN(size, (unsigned long long)data);
      if (next > offset && step != nil) {
        step(next - offset);
      }
      offset = next;
      if (offset >= size) {
        break;
      }
      off_t hole = GWSeekHole(in, (off_t)offset);
      length = (hole < 0 ? size : MIN(size, (unsigned long long)hole)) - offset;
      if (lseek(in, (off_t)offset, SEEK_SET) < 0 || lseek(out, (off_t)offset, SEEK_SET) < 0) {
        result = errno;
        break;
      }
    }
    result = -1;
#if defined(__linux__)
    unsigned long long writtenBefore = written;
    result = CopyInKernel(in, out, length, check, step, chunk);
    if (result > 0 && result != ECANCELED) {
      /* Any other kernel error is retried once the plain way. */
      if (lseek(in, (off_t)offset, SEEK_SET) >= 0 && ftruncate(out, (off_t)offset) == 0 &&
          lseek(out, (off_t)offset, SEEK_SET) >= 0) {
        result = -1;
        written = writtenBefore;
        flushed = MIN(flushed, writtenBefore);
      }
    }
#endif
    if (result == -1) {
      buffer = buffer != NULL ? buffer : malloc(GWCopyChunk);
      result = buffer == NULL ? ENOMEM : CopyPlain(in, out, length, check, step, buffer, chunk);
    }
    if (result != 0 || !sparse) {
      break;
    }
    offset += length;
  }
  free(buffer);
  if (result == 0 && sparse && ftruncate(out, (off_t)size) != 0) {
    /* A hole at the end is made by the size alone. */
    result = errno;
  }

  if (flushError != 0) {
    result = flushError;
  }
  if (result == 0 && writeThrough != nil && flushed > 0 && written > flushed) {
    /* A big file counts as copied only once all of it is on the device. */
    result = FlushRange(out, flushed, written - flushed);
    if (result == 0 && progress != nil) {
      progress(written - flushed);
    }
  }
  if (result == 0) {
    ApplyMetadata(out, &st);
    long listed;
    if (!CopyAttributes(in, out, &listed) && attributesFailed != NULL) {
      *attributesFailed = YES;
    }
    if (listed != 0) {
      /* The lists are attributes: a source without any has none. */
      CopyAccessLists(in, out, NO);
    }
    struct stat made;
    if (facts != NULL && fstat(out, &made) == 0) {
      /* What the caller would ask the two paths again for. */
      facts->identityKnown = YES;
      facts->device = (unsigned long long)made.st_dev;
      facts->inode = (unsigned long long)made.st_ino;
      facts->attributesKnown = listed != -2;
      facts->sourceHasAttributes = listed > 0;
    }
    CopyFlags(in, out, &st);
#if defined(POSIX_FADV_DONTNEED)
    /* Keep a big copy from pushing the user's programs out of memory.  The
     * source's pages are normally clean and go at no cost; the copy's go only once
     * they are on the device.  Dropping dirty pages starts their writeback
     * and frees nothing until it ends, which made every paste wait for
     * the disk.  The same holds for a source written moments ago, so only
     * one that has been quiet for a while is dropped. */
    if (flushed > 0) {
      (void)posix_fadvise(out, 0, 0, POSIX_FADV_DONTNEED);
    }
    if (GWSourceCacheMayBeDropped((double)st.st_mtime, (double)time(NULL))) {
      (void)posix_fadvise(in, 0, 0, POSIX_FADV_DONTNEED);
    }
#endif
  }
  close(in);
  /* Network file systems report late write failures on close. */
  if (close(out) != 0 && result == 0) {
    result = errno;
  }
  if (result == 0 && writeThrough != nil && flushed == 0) {
    if (progress != nil) {
      progress(written);
    }
    [writeThrough notePendingBytes:written];
  }
  if (result != 0) {
    /* Half a file looks like the real thing and is worse than none
     * (S-OPS-111). */
    unlink([destination fileSystemRepresentation]);
    return Fail(error, result, result == ECANCELED ? destination : source);
  }
  return YES;
}

#pragma mark - Metadata in the sidecar (S-OPS-302)

BOOL GWFolderKeepsMetadataInSidecars(NSString *folder)
{
  NSString *type = GWFileSystemTypeAtPath(folder);
  return type != nil && GWFileSystemTypeWantsAppleDouble(type);
}

/* The user attribute names of path, without their namespace. */
static NSArray *UserAttributeNames(NSString *path)
{
  const char *file = [path fileSystemRepresentation];
  ssize_t size = GWXattrList(file, NULL, 0);
  if (size <= 0) {
    return @[];
  }
  NSMutableData *list = [NSMutableData dataWithLength:(NSUInteger)size];
  size = GWXattrList(file, [list mutableBytes], [list length]);
  NSMutableArray *names = [NSMutableArray array];
  const char *cursor = [list bytes];
  const char *end = cursor + (size > 0 ? size : 0);
  for (; cursor < end; cursor += strlen(cursor) + 1) {
    if (strncmp(cursor, "user.", 5) == 0 && cursor[5] != '\0') {
      [names addObject:[NSString stringWithUTF8String:cursor + 5]];
    }
  }
  return names;
}

static NSData *UserAttribute(NSString *path, NSString *name)
{
  const char *file = [path fileSystemRepresentation];
  const char *key = [[@"user." stringByAppendingString:name] UTF8String];
  ssize_t size = GWXattrGet(file, key, NULL, 0);
  if (size < 0) {
    return nil;
  }
  NSMutableData *value = [NSMutableData dataWithLength:(NSUInteger)size];
  size = GWXattrGet(file, key, [value mutableBytes], [value length]);
  if (size < 0) {
    return nil;
  }
  [value setLength:(NSUInteger)size];
  return value;
}

BOOL GWItemAppleDouble(NSString *path, GSAppleDouble **companion, NSArray **names)
{
  NSArray *attributes = UserAttributeNames(path);
  NSData *own = nil;
  struct stat st;
  NSString *ownPath = GWSidecarPath(path);
  *companion = nil;
  *names = attributes;
  if (lstat([ownPath fileSystemRepresentation], &st) == 0 && S_ISREG(st.st_mode)) {
    own = [NSData dataWithContentsOfFile:ownPath];
  }
  if ([attributes count] == 0 && own == nil) {
    return YES;
  }
  /* The item's own sidecar first, then its attributes over it, as the
   * attributes are what it shows here. */
  GSAppleDouble *sidecar = own != nil ? [[GSAppleDouble alloc] initWithData:own] : nil;
  if (sidecar == nil) {
    sidecar = [[GSAppleDouble alloc] init];
  }
  for (NSString *name in attributes) {
    NSData *value = UserAttribute(path, name);
    if (value == nil) {
      return NO;
    }
    if ([name isEqualToString:@"com.apple.FinderInfo"]) {
      [sidecar setFinderInfo:value];
    }
    else if ([name isEqualToString:@"com.apple.ResourceFork"]) {
      [sidecar setResourceFork:value];
    }
    else {
      [sidecar setXattr:value forKey:name];
    }
  }
  *companion = sidecar;
  return YES;
}

BOOL GWMoveMetadataToSidecar(NSString *source, NSString *destination)
{
  GSAppleDouble *sidecar = nil;
  NSArray *names = nil;
  if (!GWItemAppleDouble(source, &sidecar, &names)) {
    return NO;
  }
  if (sidecar == nil) {
    return YES;
  }
  NSString *folder = [destination stringByDeletingLastPathComponent];
  NSData *data = GWFolderKeepsMetadataInSidecars(folder)
                     ? [GSFileMetadata macVolumeSidecarDataFor:sidecar keepQuarantine:YES]
                     : [sidecar appleDoubleData];
  if (data != nil && ![data writeToFile:GWSidecarPath(destination) atomically:YES]) {
    return NO;
  }
  /* The attributes already written would show something else than the
   * sidecar where they are kept after all. */
  const char *file = [destination fileSystemRepresentation];
  for (NSString *name in names) {
    (void)GWXattrRemove(file, [[@"user." stringByAppendingString:name] UTF8String]);
  }
  return YES;
}

BOOL GWCopyFolderMetadata(NSString *source, NSString *destination)
{
  struct stat st;
  if (lstat([source fileSystemRepresentation], &st) != 0) {
    return NO;
  }
  if (!S_ISDIR(st.st_mode)) {
    ApplyMetadataAtPath([destination fileSystemRepresentation], &st);
    return YES;
  }
  int from = open([source fileSystemRepresentation], O_RDONLY | O_NOFOLLOW | O_DIRECTORY);
  int to = open([destination fileSystemRepresentation], O_RDONLY | O_NOFOLLOW | O_DIRECTORY);
  BOOL ok = from >= 0 && to >= 0;
  if (ok) {
    ok = GWCopyExtendedAttributes(from, to);
    ApplyMetadata(to, &st);
    CopyAccessLists(from, to, YES);
    CopyFlags(from, to, &st);
  }
  if (from >= 0) {
    close(from);
  }
  if (to >= 0) {
    close(to);
  }
  return ok;
}

/* Returns whether path is gone.  A failure is passed to onError; when it
 * says stop, *stopped is set and nothing more is attempted.  A folder whose
 * contents could not all go is left without a second question. */
/* unlink or rmdir; with unlock, an item refused for its flags or its
 * folder's is unlocked and tried once more (S-OPS-319). */
static int RemoveItem(const char *path, BOOL folder, BOOL unlock)
{
  int result = folder ? rmdir(path) : unlink(path);
  if (result != 0 && errno == EPERM && unlock) {
    char parent[PATH_MAX];
    snprintf(parent, sizeof(parent), "%s", path);
    char *slash = strrchr(parent, '/');
    if (slash != NULL && slash != parent) {
      *slash = '\0';
      (void)UnlockItem(parent);
    }
    (void)UnlockItem(path);
    result = folder ? rmdir(path) : unlink(path);
  }
  return result;
}

static BOOL RemoveTree(NSString *path, BOOL (^onError)(NSError *error), BOOL *stopped, BOOL unlock)
{
  const char *cpath = [path fileSystemRepresentation];
  struct stat st;
  if (lstat(cpath, &st) != 0) {
    if (errno == ENOENT) {
      return YES;
    }
    *stopped = onError == nil || !onError(GWPOSIXError(errno, path));
    return NO;
  }
  if (!S_ISDIR(st.st_mode)) {
    if (RemoveItem(cpath, NO, unlock) != 0) {
      *stopped = onError == nil || !onError(GWPOSIXError(errno, path));
      return NO;
    }
    return YES;
  }
  DIR *dir = opendir(cpath);
  if (dir == NULL) {
    *stopped = onError == nil || !onError(GWPOSIXError(errno, path));
    return NO;
  }
  NSMutableArray *names = [NSMutableArray array];
  struct dirent *entry;
  BOOL undecodable = NO;
  while ((entry = readdir(dir)) != NULL) {
    if (strcmp(entry->d_name, ".") == 0 || strcmp(entry->d_name, "..") == 0) {
      continue;
    }
    NSString *name =
        [[NSFileManager defaultManager] stringWithFileSystemRepresentation:entry->d_name
                                                                    length:strlen(entry->d_name)];
    if (name != nil) {
      [names addObject:name];
    }
    else {
      undecodable = YES;
    }
  }
  closedir(dir);
  BOOL all = !undecodable;
  for (NSString *name in names) {
    if (!RemoveTree([path stringByAppendingPathComponent:name], onError, stopped, unlock)) {
      all = NO;
    }
    if (*stopped) {
      return NO;
    }
  }
  if (!all) {
    return NO;
  }
  if (RemoveItem(cpath, YES, unlock) != 0) {
    *stopped = onError == nil || !onError(GWPOSIXError(errno, path));
    return NO;
  }
  return YES;
}

BOOL GWRemoveTree(NSString *path, BOOL (^onError)(NSError *error))
{
  BOOL stopped = NO;
  return RemoveTree(path, onError, &stopped, NO);
}

BOOL GWRemoveReplacedTree(NSString *path)
{
  BOOL stopped = NO;
  return RemoveTree(path, nil, &stopped, YES);
}
