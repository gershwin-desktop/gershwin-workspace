/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A copy carries access control lists, a folder's default list included,
 * and as the superuser what only the superuser may set: file capabilities
 * and trusted attributes on Linux (S-OPS-318).  The mirror copy of a system
 * installation (cpdup) keeps neither; a copy keeps more than it. */

#if defined(__linux__)
#define _GNU_SOURCE 1
#endif

#import "GWFileCopier.h"
#import "OpsTestSupport.h"
#import "Testing.h"
#include <unistd.h>
#if defined(__linux__)
#include <stdint.h>
#include <sys/xattr.h>
#elif defined(__FreeBSD__)
#include <sys/acl.h>
#endif

/* An access control list granting one more user read access.  NO where the
 * system or the file system has none. */
static BOOL SetAccessList(NSString *path, BOOL folderDefault)
{
#if defined(__linux__)
  /* The kernel's POSIX ACL value: a version word, then tag, permissions
   * and id per entry (user::rw-, user:12345:r--, group::r--, mask::r--,
   * other::---). */
  struct {
    uint32_t version;
    struct {
      uint16_t tag;
      uint16_t perm;
      uint32_t id;
    } entries[5];
  } acl = { 2,
            { { 0x01, 6, 0xffffffff },
              { 0x02, 4, 12345 },
              { 0x04, 4, 0xffffffff },
              { 0x10, 4, 0xffffffff },
              { 0x20, 0, 0xffffffff } } };
  return setxattr([path fileSystemRepresentation],
                  folderDefault ? "system.posix_acl_default" : "system.posix_acl_access", &acl,
                  sizeof(acl), 0) == 0;
#elif defined(__FreeBSD__)
  const char *file = [path fileSystemRepresentation];
  BOOL nfs4 = pathconf(file, _PC_ACL_NFS4) > 0;
  if (folderDefault) {
    /* Inheritance is part of an NFSv4 list itself. */
    acl_t list =
        nfs4 ? NULL : acl_from_text("user::rwx,user:12345:r-x,group::r-x,mask::r-x,other::---");
    BOOL ok = list != NULL && acl_set_file(file, ACL_TYPE_DEFAULT, list) == 0;
    if (list != NULL) {
      acl_free(list);
    }
    return ok;
  }
  acl_t acl = acl_get_file(file, nfs4 ? ACL_TYPE_NFS4 : ACL_TYPE_ACCESS);
  if (acl == NULL) {
    return NO;
  }
  acl_t extra = acl_from_text(nfs4 ? "user:12345:read_data::allow"
                                   : "user::rw-,user:12345:r--,group::r--,mask::r--,other::---");
  BOOL ok = NO;
  if (extra != NULL) {
    if (nfs4) {
      acl_entry_t from, to;
      if (acl_get_entry(extra, ACL_FIRST_ENTRY, &from) == 1 &&
          acl_create_entry_np(&acl, &to, 0) == 0 && acl_copy_entry(to, from) == 0) {
        ok = acl_set_file(file, ACL_TYPE_NFS4, acl) == 0;
      }
    }
    else {
      ok = acl_set_file(file, ACL_TYPE_ACCESS, extra) == 0;
    }
    acl_free(extra);
  }
  acl_free(acl);
  return ok;
#else
  (void)path;
  (void)folderDefault;
  return NO;
#endif
}

/* The list in a comparable form. */
static NSString *AccessList(NSString *path, BOOL folderDefault)
{
#if defined(__linux__)
  char value[256];
  ssize_t size = getxattr([path fileSystemRepresentation],
                          folderDefault ? "system.posix_acl_default" : "system.posix_acl_access",
                          value, sizeof(value));
  if (size <= 0) {
    return nil;
  }
  return [[NSData dataWithBytes:value length:(NSUInteger)size] description];
#elif defined(__FreeBSD__)
  const char *file = [path fileSystemRepresentation];
  BOOL nfs4 = pathconf(file, _PC_ACL_NFS4) > 0;
  acl_t acl = acl_get_file(file, folderDefault ? ACL_TYPE_DEFAULT
                                 : nfs4        ? ACL_TYPE_NFS4
                                               : ACL_TYPE_ACCESS);
  if (acl == NULL) {
    return nil;
  }
  char *text = acl_to_text_np(acl, NULL, ACL_TEXT_NUMERIC_IDS);
  NSString *result = text != NULL ? [NSString stringWithUTF8String:text] : nil;
  if (text != NULL) {
    acl_free(text);
  }
  acl_free(acl);
  return result;
#else
  (void)path;
  (void)folderDefault;
  return nil;
#endif
}

#if defined(__linux__)
static NSData *Attribute(NSString *path, const char *name)
{
  char value[256];
  ssize_t size = getxattr([path fileSystemRepresentation], name, value, sizeof(value));
  return size < 0 ? nil : [NSData dataWithBytes:value length:(NSUInteger)size];
}
#endif

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  NSString *src = P(root, @"src");
  NSString *dst = P(root, @"dst");
  MakeFolder(root, @"src");
  MakeFolder(root, @"dst");
  GWOperationQueue *queue = MakeQueue(root);
  ScriptedDelegate *d = [[ScriptedDelegate new] autorelease];
  NSString *t = P(src, @"tree");
  NSString *c = P(dst, @"tree");

  MakeFolder(src, @"tree");
  WriteText(P(t, @"acl"), @"acl");
  BOOL fileList = SetAccessList(P(t, @"acl"), NO);
  MakeFolder(t, @"inherits");
  BOOL folderList = SetAccessList(P(t, @"inherits"), YES);
#if defined(__linux__)
  /* cap_net_raw, permitted and effective, as ping carries it. */
  uint32_t capability[5] = { 0x02000001, 1 << 13, 0, 0, 0 };
  WriteText(P(t, @"ping"), @"#!/bin/sh\n");
  BOOL privileged =
      geteuid() == 0 &&
      setxattr([P(t, @"ping") fileSystemRepresentation], "security.capability", capability,
               sizeof(capability), 0) == 0 &&
      setxattr([P(t, @"ping") fileSystemRepresentation], "trusted.gw-test", "t", 1, 0) == 0;
#endif

  GWOperation *op = Run(queue, GWOperationKindCopy, src, dst, @[ @"tree" ], d);
  PASS(op.state == GWOperationStateDone && [d.errors count] == 0,
       "the tree copies without an error")

  if (fileList) {
    PASS(AccessList(P(c, @"acl"), NO) != nil &&
             [AccessList(P(c, @"acl"), NO) isEqual:AccessList(P(t, @"acl"), NO)],
         "a file's access control list travels with the copy")
  }
  else {
    NSLog(@"no access control lists here: not checked");
  }
  if (folderList) {
    PASS(AccessList(P(c, @"inherits"), YES) != nil &&
             [AccessList(P(c, @"inherits"), YES) isEqual:AccessList(P(t, @"inherits"), YES)],
         "a folder's default access control list travels with the copy")
  }
#if defined(__linux__)
  if (privileged) {
    PASS([Attribute(P(c, @"ping"), "security.capability")
             isEqual:Attribute(P(t, @"ping"), "security.capability")],
         "as root a file keeps its capabilities")
    PASS([Attribute(P(c, @"ping"), "trusted.gw-test") isEqual:[NSData dataWithBytes:"t" length:1]],
         "as root a file keeps its trusted attributes")
  }
#endif

  RemoveFolder(root);
  [pool release];
  return 0;
}
