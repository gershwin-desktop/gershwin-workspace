/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Pure rules of the Cloud client that need no daemon: the kinds table
 * and how a sign-in's fields become rclone settings (Q-A-0008 to
 * Q-A-0013). */

#import <Foundation/Foundation.h>
#import "CloudRCClient.h"
#include "CloudSignIn.m"
#import "Testing.h"

static NSDictionary *Params(CloudStorageKind kind, NSString *server, NSString *user)
{
  NSString *type = nil;

  return CloudRCRemoteParameters(kind, server, user, @"pw", &type);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-A-0008 required fields checked before sign-in")
  PASS(Params(CloudStorageNextcloud, @"", @"u") == nil,
       "a kind with a server field and no server gives no settings");
  PASS(Params(CloudStorageNextcloud, @"   \n", @"u") == nil, "blank space is no server");
  PASS(Params(CloudStorageGoogleDrive, @"", nil) != nil,
       "a browser sign-in kind has no server field to require");
  END_SET("Q-A-0008 required fields checked before sign-in")

  START_SET("Q-A-0009 kinds gated by rclone version")
  NSUInteger count = 0;
  const CloudStorageKindInfo *kinds = CloudStorageKinds(&count);
  PASS(count > 0, "the table has kinds");
  PASS(CloudStorageKindInfoFor(CloudStorageSMB)->minimumRclone == 1061000,
       "a Windows share needs rclone 1.61");
  NSUInteger gated = 0;
  for (NSUInteger i = 0; i < count; i++) {
    if (kinds[i].minimumRclone != 0) {
      gated++;
    }
  }
  PASS(gated == 1, "no other kind is gated");
  END_SET("Q-A-0009 kinds gated by rclone version")

  START_SET("Q-A-0010 folder below the top of a storage")
  NSDictionary *smb = Params(CloudStorageSMB, @"\\\\host\\share", @"u");
  PASS_EQUAL([smb objectForKey:CloudRCFolderKey], @"share", "a Windows share's folder is kept");
  PASS_EQUAL([smb objectForKey:@"host"], @"host", "and the host stays the server");
  NSDictionary *s3 = Params(CloudStorageMinIO, @"http://h:9000/photos", @"k");
  PASS_EQUAL([s3 objectForKey:CloudRCFolderKey], @"photos", "a bucket is kept as the folder");
  PASS_EQUAL([s3 objectForKey:@"endpoint"], @"http://h:9000", "the endpoint has no bucket");
  PASS_EQUAL([Params(CloudStorageB2, @"mybucket", @"id") objectForKey:CloudRCFolderKey],
             @"mybucket", "a Backblaze B2 bucket is the folder");
  PASS_EQUAL([Params(CloudStorageSeafile, @"https://h/My Library", @"u") objectForKey:@"library"],
             @"My Library", "a Seafile library goes to its own parameter");
  END_SET("Q-A-0010 folder below the top of a storage")

  START_SET("Q-A-0012 domain before user name")
  NSDictionary *dom = Params(CloudStorageSMB, @"host/share", @"OFFICE\\ann");
  PASS_EQUAL([dom objectForKey:@"domain"], @"OFFICE", "the domain is split off");
  PASS_EQUAL([dom objectForKey:@"user"], @"ann", "the user keeps the name only");
  NSDictionary *plain = Params(CloudStorageSMB, @"host/share", @"ann");
  PASS([plain objectForKey:@"domain"] == nil && [[plain objectForKey:@"user"] isEqual:@"ann"],
       "without a domain none is set");
  PASS([[Params(CloudStorageFTP, @"host", @"a\\b") objectForKey:@"user"] isEqual:@"a\\b"],
       "other kinds keep a backslash in the user");
  END_SET("Q-A-0012 domain before user name")

  START_SET("Q-A-0013 sign-in settings base64 without padding")
  NSString *one = CloudSignInEncode(@{ @"a" : @"b" });
  NSString *two = CloudSignInEncode(@{ @"ab" : @"cd" });
  PASS(![one containsString:@"="] && ![two containsString:@"="], "no padding characters");
  PASS_EQUAL(CloudSignInDecode(one), (@{ @"a" : @"b" }), "an unpadded value decodes back");
  PASS_EQUAL(CloudSignInDecode(two), (@{ @"ab" : @"cd" }), "also when two characters are cut");
  END_SET("Q-A-0013 sign-in settings base64 without padding")

  [pool release];
  return 0;
}
