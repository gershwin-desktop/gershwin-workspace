/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_CloudRCClient.m - Cloud Storage speaks to rclone's remote control
 * daemon with the password Sharing stored, sets up storages with the
 * parameters rclone expects, mounts and unmounts them, and passes on what
 * went wrong.  The daemon is a mock. */

#import "CloudMockRC.h"
#import "CloudRCClient.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static NSDictionary *Params(CloudMockRC *rc, NSString *path)
{
  return [[[rc callsTo:path] lastObject] objectForKey:@"params"];
}

static NSDictionary *Obj(id firstValue, ...)
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  va_list ap;
  id value = firstValue;

  va_start(ap, firstValue);
  while (value != nil) {
    [d setObject:value forKey:va_arg(ap, id)];
    value = va_arg(ap, id);
  }
  va_end(ap);
  return d;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_CloudRCClient-%d", getpid()]];
  NSString *settingsPath = [dir stringByAppendingPathComponent:@"gershwin-rc.plist"];
  CloudMockRC *rc = [[CloudMockRC alloc] initWithUser:@"gershwin" password:@"s3cret"];
  CloudRCClient *client;
  NSError *error = nil;
  NSArray *remotes;
  NSDictionary *params;
  NSDictionary *mounts;
  NSString *type = nil;
  NSArray *calls;

  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];

  /* The settings file is the switch. */
  PASS([CloudRCClient clientWithSettingsAtPath:settingsPath] == nil,
       "without the settings file Cloud Storage is off");
  [Obj([[rc url] absoluteString], @"URL", @"gershwin", @"User", @"s3cret", @"Password", nil)
      writeToFile:settingsPath
       atomically:YES];
  client = [CloudRCClient clientWithSettingsAtPath:settingsPath];
  PASS(client != nil, "with it, there is a client");

  [rc replyTo:@"rc/noop" status:200 json:[NSDictionary dictionary]];
  PASS([client isRunning], "the daemon is seen running");
  PASS([[[[rc callsTo:@"rc/noop"] lastObject] objectForKey:@"authorized"] boolValue],
       "and is asked with the stored user and password");

  [Obj(@"x", @"x", nil) writeToFile:settingsPath atomically:YES];
  PASS([CloudRCClient clientWithSettingsAtPath:settingsPath] == nil,
       "an incomplete settings file means off, too");

  /* A wrong password is explained, not shown as a status code. */
  {
    CloudRCClient *wrong = [[[CloudRCClient alloc] initWithURL:[rc url]
                                                          user:@"gershwin"
                                                      password:@"guess"] autorelease];

    PASS([wrong remotes:&error] == nil && [error code] == 401 &&
             [[error localizedDescription] rangeOfString:@"Sharing"].location != NSNotFound,
         "a refused password points to the Sharing preferences");
  }

  /* Listing. */
  [rc replyTo:@"config/listremotes"
       status:200
         json:Obj([NSArray arrayWithObjects:@"work", @"Backup", @"photos", nil], @"remotes", nil)];
  remotes = [client remotes:&error];
  PASS(([remotes isEqual:[NSArray arrayWithObjects:@"Backup", @"photos", @"work", nil]]),
       "the storages are listed in alphabetical order");
  [rc replyTo:@"config/listremotes" status:200 json:Obj([NSNull null], @"remotes", nil)];
  remotes = [client remotes:&error];
  PASS(remotes != nil && [remotes count] == 0, "none set up is an empty list, not an error");

  /* Adding. */
  [rc replyTo:@"config/create" status:200 json:[NSDictionary dictionary]];
  PASS([client addRemote:@"Home"
                    kind:CloudStorageNextcloud
                  server:@"cloud.example.org/"
                    user:@"ann"
                password:@"pw"
                   error:&error],
       "a Nextcloud storage is added");
  params = Params(rc, @"config/create");
  PASS([[params objectForKey:@"name"] isEqual:@"Home"] &&
           [[params objectForKey:@"type"] isEqual:@"webdav"],
       "as a WebDAV storage under its name");
  PASS([[[params objectForKey:@"parameters"] objectForKey:@"url"]
           isEqual:@"https://cloud.example.org/remote.php/dav/files/ann"],
       "at the WebDAV address of the account on the server (%s)",
       [[[[params objectForKey:@"parameters"] objectForKey:@"url"] description] UTF8String]);
  PASS([[[params objectForKey:@"parameters"] objectForKey:@"vendor"] isEqual:@"nextcloud"] &&
           [[[params objectForKey:@"parameters"] objectForKey:@"user"] isEqual:@"ann"] &&
           [[[params objectForKey:@"parameters"] objectForKey:@"pass"] isEqual:@"pw"],
       "with the vendor, user and password");
  PASS([[[params objectForKey:@"opt"] objectForKey:@"obscure"] boolValue] &&
           [[[params objectForKey:@"opt"] objectForKey:@"nonInteractive"] boolValue],
       "and the password is stored obscured, without rclone asking questions");

  [rc forgetCalls];
  [rc replyTo:@"config/listremotes"
       status:200
         json:Obj([NSArray arrayWithObject:@"Home"], @"remotes", nil)];
  PASS(![client addRemote:@"Home"
                     kind:CloudStorageWebDAV
                   server:@"dav.example.org"
                     user:nil
                 password:nil
                    error:&error] &&
           [[rc callsTo:@"config/create"] count] == 0,
       "a second storage of the same name is refused instead of replacing the first");
  PASS(![client addRemote:@"-bad"
                     kind:CloudStorageWebDAV
                   server:@"dav.example.org"
                     user:nil
                 password:nil
                    error:&error] &&
           ![client addRemote:@"a/b"
                         kind:CloudStorageWebDAV
                       server:@"x"
                         user:nil
                     password:nil
                        error:&error] &&
           [[rc callsTo:@"config/create"] count] == 0,
       "names rclone cannot use are refused");
  PASS(![client addRemote:@"Empty"
                     kind:CloudStorageSFTP
                   server:@"  "
                     user:@"a"
                 password:@"b"
                    error:&error] &&
           [[error localizedDescription] isEqual:@"Fill in the server field."],
       "a storage needs a server address");

  params = CloudRCRemoteParameters(CloudStorageSFTP, @"sftp://files.example.org:2222/home", @"bob",
                                   @"pw", &type);
  PASS([type isEqual:@"sftp"] && [[params objectForKey:@"host"] isEqual:@"files.example.org"] &&
           [[params objectForKey:@"port"] isEqual:@"2222"],
       "an SFTP address with scheme, port and path gives host and port");
  params =
      CloudRCRemoteParameters(CloudStorageOwnCloud, @"https://oc.example.org", @"c", @"d", &type);
  PASS([[params objectForKey:@"url"] isEqual:@"https://oc.example.org/remote.php/webdav"],
       "ownCloud is reached at its WebDAV address");
  params = CloudRCRemoteParameters(CloudStorageS3, @"s3.example.org", @"KEY", @"SECRET", &type);
  PASS([type isEqual:@"s3"] &&
           [[params objectForKey:@"endpoint"] isEqual:@"https://s3.example.org"] &&
           [[params objectForKey:@"access_key_id"] isEqual:@"KEY"] &&
           [[params objectForKey:@"secret_access_key"] isEqual:@"SECRET"],
       "S3-compatible storage takes the key pair as user and password");
  params =
      CloudRCRemoteParameters(CloudStorageS3, @"http://minio.local:9000/media", @"K", @"S", &type);
  PASS([[params objectForKey:@"endpoint"] isEqual:@"http://minio.local:9000"] &&
           [[params objectForKey:CloudRCFolderKey] isEqual:@"media"],
       "a bucket after the S3 server is where files go");
  params = CloudRCRemoteParameters(CloudStorageAmazonS3, @"eu-central-1/photos", @"K", @"S", &type);
  PASS([type isEqual:@"s3"] && [[params objectForKey:@"provider"] isEqual:@"AWS"] &&
           [[params objectForKey:@"region"] isEqual:@"eu-central-1"] &&
           [params objectForKey:@"endpoint"] == nil &&
           [[params objectForKey:CloudRCFolderKey] isEqual:@"photos"] &&
           [[params objectForKey:@"access_key_id"] isEqual:@"K"] &&
           [CloudStorageKindInfoFor(CloudStorageAmazonS3)->serverLabel isEqual:@"Region:"],
       "Amazon S3 is reached by its region");
  params = CloudRCRemoteParameters(CloudStorageWasabi, @"eu-central-2", @"K", @"S", &type);
  PASS([[params objectForKey:@"provider"] isEqual:@"Wasabi"] &&
           [[params objectForKey:@"region"] isEqual:@"eu-central-2"] &&
           [[params objectForKey:@"endpoint"] isEqual:@"https://s3.eu-central-2.wasabisys.com"] &&
           [params objectForKey:CloudRCFolderKey] == nil,
       "Wasabi is reached at the endpoint of its region");
  params = CloudRCRemoteParameters(CloudStorageCloudflareR2, @"0a1b2c/site", @"K", @"S", &type);
  PASS([[params objectForKey:@"provider"] isEqual:@"Cloudflare"] &&
           [[params objectForKey:@"endpoint"] isEqual:@"https://0a1b2c.r2.cloudflarestorage.com"] &&
           [[params objectForKey:@"region"] isEqual:@"auto"] &&
           [[params objectForKey:CloudRCFolderKey] isEqual:@"site"] &&
           [CloudStorageKindInfoFor(CloudStorageCloudflareR2)->serverLabel isEqual:@"Account ID:"],
       "Cloudflare R2 is reached at the endpoint of the account");
  params = CloudRCRemoteParameters(CloudStorageMinIO, @"nas.local:9000", @"K", @"S", &type);
  PASS([[params objectForKey:@"provider"] isEqual:@"Minio"] &&
           [[params objectForKey:@"endpoint"] isEqual:@"https://nas.local:9000"],
       "MinIO is reached at its server");
  params = CloudRCRemoteParameters(CloudStorageMega, nil, @"ann@example.org", @"pw", &type);
  PASS([type isEqual:@"mega"] && [[params objectForKey:@"user"] isEqual:@"ann@example.org"] &&
           [[params objectForKey:@"pass"] isEqual:@"pw"] &&
           CloudStorageKindInfoFor(CloudStorageMega)->serverLabel == nil &&
           [CloudStorageKindInfoFor(CloudStorageMega)->userLabel isEqual:@"Email:"],
       "Mega takes the email and password of the account");
  params = CloudRCRemoteParameters(CloudStorageSeafile, @"cloud.example.org/My Library", @"ann",
                                   @"pw", &type);
  PASS([type isEqual:@"seafile"] &&
           [[params objectForKey:@"url"] isEqual:@"https://cloud.example.org"] &&
           [[params objectForKey:@"library"] isEqual:@"My Library"] &&
           [[params objectForKey:@"user"] isEqual:@"ann"] &&
           [[params objectForKey:@"pass"] isEqual:@"pw"],
       "Seafile takes the server and its library");
  params = CloudRCRemoteParameters(CloudStorageProton, nil, @"ann@example.org", @"pw", &type);
  PASS([type isEqual:@"protondrive"] &&
           [[params objectForKey:@"username"] isEqual:@"ann@example.org"] &&
           [[params objectForKey:@"password"] isEqual:@"pw"] &&
           [CloudStorageKindInfoFor(CloudStorageProton)->title isEqual:@"Proton Drive"] &&
           [CloudStorageKindInfoFor(CloudStorageProton)->userLabel isEqual:@"Email:"],
       "Proton Drive takes the email and password of the account");
  params =
      CloudRCRemoteParameters(CloudStorageWebDAV, @"http://nas.local:8080/dav", nil, nil, &type);
  PASS([[params objectForKey:@"url"] isEqual:@"http://nas.local:8080/dav"] &&
           [params objectForKey:@"user"] == nil && [params objectForKey:@"pass"] == nil,
       "a WebDAV address is kept as given, and no empty user or password is stored");

  /* Checking, removing. */
  [rc replyTo:@"config/get" status:200 json:Obj(@"webdav", @"type", nil)];
  [rc replyTo:@"operations/list"
       status:500
         json:Obj(@"401 Unauthorized: wrong password", @"error", nil)];
  PASS(![client checkRemote:@"Home" error:&error] &&
           [[error localizedDescription] isEqual:@"401 Unauthorized: wrong password"],
       "a storage that cannot be listed passes on the server's reason");
  PASS([[Params(rc, @"operations/list") objectForKey:@"fs"] isEqual:@"Home:"],
       "the storage is listed from its top");
  [rc replyTo:@"config/delete" status:200 json:[NSDictionary dictionary]];
  PASS([client removeRemote:@"Home" error:&error] &&
           [[Params(rc, @"config/delete") objectForKey:@"name"] isEqual:@"Home"],
       "a storage is removed by its name");

  /* Mounting. */
  [rc replyTo:@"mount/listmounts"
       status:200
         json:Obj([NSArray arrayWithObject:Obj(@"Home:", @"Fs", @"/home/ann/Cloud/Home",
                                               @"MountPoint", nil)],
                  @"mountPoints", nil)];
  mounts = [client mounts:&error];
  PASS([[mounts objectForKey:@"Home"] isEqual:@"/home/ann/Cloud/Home"],
       "mounted storages are found by name");
  [rc replyTo:@"mount/mount" status:200 json:[NSDictionary dictionary]];
  PASS([client mountRemote:@"Home" at:@"/home/ann/Cloud/Home" error:&error],
       "a storage is mounted");
  params = Params(rc, @"mount/mount");
  PASS([[params objectForKey:@"fs"] isEqual:@"Home:"] &&
           [[params objectForKey:@"mountPoint"] isEqual:@"/home/ann/Cloud/Home"] &&
           [[[params objectForKey:@"vfsOpt"] objectForKey:@"CacheMode"] isEqual:@"writes"],
       "with a write cache, so that programs can save into it");
  [rc replyTo:@"mount/unmount" status:500 json:Obj(@"device or resource busy", @"error", nil)];
  PASS(![client unmountFolder:@"/home/ann/Cloud/Home" error:&error] &&
           [[error localizedDescription] isEqual:@"device or resource busy"],
       "a busy mount says so");

  /* Kinds. */
  {
    const CloudStorageKindInfo *drive = CloudStorageKindInfoFor(CloudStorageGoogleDrive);
    const CloudStorageKindInfo *dav = CloudStorageKindInfoFor(CloudStorageWebDAV);

    PASS([drive->title isEqual:@"Google Drive"] && [drive->backend isEqual:@"drive"] &&
             drive->signsIn && drive->serverLabel == nil && drive->userLabel == nil &&
             drive->passwordLabel == nil,
         "Google Drive is signed in to in the web browser, with nothing to type");
    PASS(!dav->signsIn && [dav->serverLabel isEqual:@"Server:"] &&
             [dav->userLabel isEqual:@"User:"] && [dav->passwordLabel isEqual:@"Password:"],
         "WebDAV asks for server, user and password");
  }
  params = CloudRCRemoteParameters(CloudStorageGoogleDrive, nil, nil, nil, &type);
  PASS([type isEqual:@"drive"] && [[params objectForKey:@"scope"] isEqual:@"drive"],
       "Google Drive gets to all files of the account");

  params = CloudRCRemoteParameters(CloudStorageOneDrive, nil, nil, nil, &type);
  PASS(CloudStorageKindInfoFor(CloudStorageOneDrive)->signsIn &&
           [CloudStorageKindInfoFor(CloudStorageOneDrive)->title isEqual:@"OneDrive"] &&
           [type isEqual:@"onedrive"] && [params count] == 0,
       "OneDrive is signed in to, and rclone picks the drive of the account");

  params = CloudRCRemoteParameters(CloudStorageDropbox, nil, nil, nil, &type);
  PASS(CloudStorageKindInfoFor(CloudStorageDropbox)->signsIn &&
           [CloudStorageKindInfoFor(CloudStorageDropbox)->title isEqual:@"Dropbox"] &&
           [type isEqual:@"dropbox"] && [params count] == 0,
       "Dropbox is signed in to");

  params = CloudRCRemoteParameters(CloudStorageBox, nil, nil, nil, &type);
  PASS(CloudStorageKindInfoFor(CloudStorageBox)->signsIn &&
           [CloudStorageKindInfoFor(CloudStorageBox)->title isEqual:@"Box"] &&
           [type isEqual:@"box"] && [params count] == 0,
       "Box is signed in to");

  params = CloudRCRemoteParameters(CloudStoragePCloud, nil, nil, nil, &type);
  PASS(CloudStorageKindInfoFor(CloudStoragePCloud)->signsIn &&
           [CloudStorageKindInfoFor(CloudStoragePCloud)->title isEqual:@"pCloud"] &&
           [type isEqual:@"pcloud"] && [params count] == 0,
       "pCloud is signed in to");

  params = CloudRCRemoteParameters(CloudStorageYandex, nil, nil, nil, &type);
  PASS(CloudStorageKindInfoFor(CloudStorageYandex)->signsIn &&
           [CloudStorageKindInfoFor(CloudStorageYandex)->title isEqual:@"Yandex Disk"] &&
           [type isEqual:@"yandex"] && [params count] == 0,
       "Yandex Disk is signed in to");

  params = CloudRCRemoteParameters(CloudStorageZoho, @" EU ", nil, nil, &type);
  PASS(CloudStorageKindInfoFor(CloudStorageZoho)->signsIn &&
           [CloudStorageKindInfoFor(CloudStorageZoho)->title isEqual:@"Zoho WorkDrive"] &&
           [CloudStorageKindInfoFor(CloudStorageZoho)->serverLabel isEqual:@"Region:"] &&
           [type isEqual:@"zoho"] && [params count] == 1 &&
           [[params objectForKey:@"region"] isEqual:@"eu"],
       "Zoho WorkDrive is signed in to at the region of the account");

  params = CloudRCRemoteParameters(CloudStorageSMB, @"smb://nas.local:1445/Team Files/",
                                   @"OFFICE\\ann", @"pw", &type);
  PASS([type isEqual:@"smb"] && [[params objectForKey:@"host"] isEqual:@"nas.local"] &&
           [[params objectForKey:@"port"] isEqual:@"1445"] &&
           [[params objectForKey:@"domain"] isEqual:@"OFFICE"] &&
           [[params objectForKey:@"user"] isEqual:@"ann"] &&
           [[params objectForKey:@"pass"] isEqual:@"pw"] &&
           [[params objectForKey:CloudRCFolderKey] isEqual:@"Team Files"],
       "a Windows share takes server, port, share, and a user written with its domain");
  params = CloudRCRemoteParameters(CloudStorageSMB, @"\\\\nas\\docs", nil, nil, &type);
  PASS([[params objectForKey:@"host"] isEqual:@"nas"] &&
           [[params objectForKey:CloudRCFolderKey] isEqual:@"docs"],
       "and is understood when written the Windows way (%s)", [[params description] UTF8String]);
  params = CloudRCRemoteParameters(CloudStorageSMB, @"nas/docs", @"ann", nil, &type);
  PASS([[params objectForKey:@"host"] isEqual:@"nas"] && [params objectForKey:@"domain"] == nil &&
           [params objectForKey:@"port"] == nil &&
           [CloudStorageKindInfoFor(CloudStorageSMB)->title isEqual:@"Windows Share (SMB)"],
       "without a domain or port rclone's defaults stay");

  [rc replyTo:@"config/listremotes" status:200 json:Obj([NSNull null], @"remotes", nil)];
  PASS(![client addRemote:@"NAS"
                     kind:CloudStorageSMB
                   server:@"nas.local"
                     user:@"ann"
                 password:@"pw"
                    error:&error] &&
           [[error localizedDescription] rangeOfString:@"share"].location != NSNotFound,
       "a Windows share cannot be added without its share: its top holds only shares");
  [rc replyTo:@"config/listremotes" status:200 json:Obj([NSNull null], @"remotes", nil)];
  PASS(![client addRemote:@"Photos"
                     kind:CloudStorageAmazonS3
                   server:@"eu-central-1/"
                     user:@"K"
                 password:@"S"
                    error:&error] &&
           [[error localizedDescription] rangeOfString:@"eu-central-1/photos"].location !=
               NSNotFound,
       "S3 storage cannot be added without its bucket: the top of an account holds only "
       "buckets");
  [rc replyTo:@"config/listremotes" status:200 json:Obj([NSNull null], @"remotes", nil)];
  PASS(![client addRemote:@"Files"
                     kind:CloudStorageSeafile
                   server:@"cloud.example.org"
                     user:@"ann"
                 password:@"pw"
                    error:&error] &&
           [[error localizedDescription] rangeOfString:@"cloud.example.org/My Library"].location !=
               NSNotFound,
       "Seafile cannot be added without its library: the top of an account holds only "
       "libraries");
  [rc replyTo:@"config/get"
       status:200
         json:Obj(@"smb", @"type", @"Team Files", CloudRCFolderKey, nil)];
  [rc replyTo:@"mount/mount" status:200 json:[NSDictionary dictionary]];
  [rc replyTo:@"operations/list" status:200 json:Obj([NSArray array], @"list", nil)];
  PASS([client mountRemote:@"NAS" at:@"/home/ann/Cloud/NAS" error:&error] &&
           [[Params(rc, @"mount/mount") objectForKey:@"fs"] isEqual:@"NAS:Team Files"],
       "a storage with a folder is mounted from that folder");
  PASS([client checkRemote:@"NAS" error:&error] &&
           [[Params(rc, @"operations/list") objectForKey:@"fs"] isEqual:@"NAS:Team Files"],
       "and checked there");
  [rc replyTo:@"mount/listmounts"
       status:200
         json:Obj([NSArray arrayWithObject:Obj(@"NAS:Team Files", @"Fs", @"/home/ann/Cloud/NAS",
                                               @"MountPoint", nil)],
                  @"mountPoints", nil)];
  PASS([[[client mounts:&error] objectForKey:@"NAS"] isEqual:@"/home/ann/Cloud/NAS"],
       "and found mounted under its name");
  [rc replyTo:@"config/get" status:200 json:Obj(@"webdav", @"type", nil)];

  params = CloudRCRemoteParameters(CloudStorageB2, @" photos ", @"KEYID", @"APPKEY", &type);
  PASS([type isEqual:@"b2"] && [[params objectForKey:@"account"] isEqual:@"KEYID"] &&
           [[params objectForKey:@"key"] isEqual:@"APPKEY"] &&
           [[params objectForKey:CloudRCFolderKey] isEqual:@"photos"] &&
           [CloudStorageKindInfoFor(CloudStorageB2)->serverLabel isEqual:@"Bucket:"] &&
           [CloudStorageKindInfoFor(CloudStorageB2)->userLabel isEqual:@"Key ID:"],
       "Backblaze B2 takes a bucket, where files go, and an application key");

  /* What the installed rclone has. */
  [rc replyTo:@"config/providers"
       status:200
         json:Obj([NSArray arrayWithObjects:Obj(@"drive", @"Name", nil),
                                            Obj(@"webdav", @"Name", nil), nil],
                  @"providers", nil)];
  PASS(([[client backends:&error] isEqual:[NSSet setWithObjects:@"drive", @"webdav", nil]]),
       "the kinds of storage rclone has are known");

  [rc replyTo:@"config/providers"
       status:200
         json:Obj([NSArray
                      arrayWithObjects:Obj(@"drive", @"Name", nil), Obj(@"smb", @"Name", nil), nil],
                  @"providers", nil)];
  [rc replyTo:@"core/version"
       status:200
         json:Obj([NSArray arrayWithObjects:[NSNumber numberWithInt:1], [NSNumber numberWithInt:60],
                                            [NSNumber numberWithInt:1], nil],
                  @"decomposed", nil)];
  PASS(([[client availableKinds:&error]
           isEqual:[NSArray arrayWithObject:[NSNumber numberWithInt:CloudStorageGoogleDrive]]]),
       "rclone 1.60 is not offered for Windows shares: it puts a folder named \".\" into "
       "each share it uploads to");
  [rc replyTo:@"core/version"
       status:200
         json:Obj([NSArray arrayWithObjects:[NSNumber numberWithInt:1], [NSNumber numberWithInt:61],
                                            [NSNumber numberWithInt:0], nil],
                  @"decomposed", nil)];
  PASS(([[client availableKinds:&error]
           isEqual:[NSArray arrayWithObjects:[NSNumber numberWithInt:CloudStorageGoogleDrive],
                                             [NSNumber numberWithInt:CloudStorageSMB], nil]]),
       "from 1.61 on it is, and kinds come in the order of the dialog");

  /* rclone asks questions after a sign-in even when told not to. */
  [rc forgetCalls];
  [rc replyTo:@"config/listremotes" status:200 json:Obj([NSNull null], @"remotes", nil)];
  [rc replyTo:@"config/create"
      withSequence:[NSArray arrayWithObjects:Obj(@"*oauth-confirm,,,", @"State",
                                                 Obj(@"config_refresh_token", @"Name", @"true",
                                                     @"ValueStr", nil),
                                                 @"Option", @"", @"Error", nil),
                                             Obj(@"choose,,,", @"State",
                                                 Obj(@"config_type", @"Name", @"onedrive",
                                                     @"ValueStr", nil),
                                                 @"Option", @"", @"Error", nil),
                                             Obj(@"", @"State", nil), nil]];
  PASS([client addRemote:@"Drive"
                    kind:CloudStorageGoogleDrive
                  server:nil
                    user:nil
                password:nil
                settings:Obj(@"{\"access_token\":\"a\"}", @"token", nil)
                   error:&error],
       "a signed-in storage is added");
  calls = [rc callsTo:@"config/create"];
  PASS([calls count] == 3, "after rclone's two questions are answered");
  params = [[calls objectAtIndex:0] objectForKey:@"params"];
  PASS([[params objectForKey:@"type"] isEqual:@"drive"] &&
           [[[params objectForKey:@"parameters"] objectForKey:@"token"]
               isEqual:@"{\"access_token\":\"a\"}"] &&
           [[[params objectForKey:@"parameters"] objectForKey:@"scope"] isEqual:@"drive"],
       "with the settings of the sign-in");
  params = [[calls objectAtIndex:1] objectForKey:@"params"];
  PASS([[[params objectForKey:@"opt"] objectForKey:@"continue"] boolValue] &&
           [[[params objectForKey:@"opt"] objectForKey:@"state"] isEqual:@"*oauth-confirm,,,"] &&
           [[[params objectForKey:@"opt"] objectForKey:@"result"] isEqual:@"false"],
       "the daemon is not let to start a second sign-in");
  params = [[calls objectAtIndex:2] objectForKey:@"params"];
  PASS([[[params objectForKey:@"opt"] objectForKey:@"state"] isEqual:@"choose,,,"] &&
           [[[params objectForKey:@"opt"] objectForKey:@"result"] isEqual:@"onedrive"],
       "other questions get rclone's own default");

  [rc forgetCalls];
  [rc replyTo:@"config/delete" status:200 json:[NSDictionary dictionary]];
  [rc replyTo:@"config/create"
       status:200
         json:Obj(@"drives,,,", @"State", Obj(@"config_driveid", @"Name", @"", @"ValueStr", nil),
                  @"Option", @"no drives found", @"Error", nil)];
  PASS(![client addRemote:@"Drive"
                     kind:CloudStorageGoogleDrive
                   server:nil
                     user:nil
                 password:nil
                 settings:Obj(@"t", @"token", nil)
                    error:&error] &&
           [[error localizedDescription] isEqual:@"no drives found"],
       "rclone's complaint ends the setup, with its reason");
  PASS([[rc callsTo:@"config/create"] count] < 30 && [[Params(rc, @"config/delete")
                                                         objectForKey:@"name"] isEqual:@"Drive"],
       "and the half set up storage is removed");

  [rc forgetCalls];
  PASS(![client checkNewRemoteName:@"-x" error:&error] &&
           [[rc callsTo:@"config/listremotes"] count] == 0,
       "a name is checked before anyone signs in");

  /* No daemon. */
  [rc stop];
  PASS(![client isRunning], "a daemon that is gone is seen as not running");
  PASS([client remotes:&error] == nil && error != nil, "and calls to it fail with an error");

  [fm removeItemAtPath:dir error:NULL];
  [rc release];
  [arp release];
  return 0;
}
