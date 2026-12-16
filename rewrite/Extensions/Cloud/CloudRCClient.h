/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Cloud Storage talks to cloud services through rclone's remote control
 * daemon ("rclone rcd"), which the Cloud tab of the Sharing preferences
 * starts.  The daemon answers on localhost only, and only to the user and
 * password Sharing stored in the settings file below: without them any
 * other user of the computer could read the stored cloud passwords through
 * the daemon.  This class is the client of that daemon; it knows nothing of
 * menus or windows.
 *
 * Every call blocks until the daemon answers, so the slow ones (mounting,
 * checking a new storage) are made off the main thread.  Files are copied
 * to a storage by Workspace's own Copy into the mounted storage. */

#import <Foundation/Foundation.h>

/* Errors the daemon reports carry its HTTP status as the code and its
 * message as the localized description. */
extern NSString *const CloudRCErrorDomain;

/* The settings file the Sharing preferences write when Cloud Storage is
 * turned on, and remove when it is turned off: a property list with the
 * keys below, readable by its owner only. */
extern NSString *const CloudRCSettingsURLKey;
extern NSString *const CloudRCSettingsUserKey;
extern NSString *const CloudRCSettingsPasswordKey;

/* The folder of the service a storage stands for, when not its top (the
 * share of a Windows server or the bucket of an S3 or Backblaze B2 account,
 * whose tops hold only shares or buckets).  rclone has
 * no such setting; it keeps the key with the storage's settings all the
 * same, and storages are mounted and checked from there. */
extern NSString *const CloudRCFolderKey;

typedef enum {
  CloudStorageWebDAV,
  CloudStorageNextcloud,
  CloudStorageOwnCloud,
  CloudStorageSFTP,
  CloudStorageFTP,
  CloudStorageS3,
  CloudStorageGoogleDrive,
  CloudStorageOneDrive,
  CloudStorageDropbox,
  CloudStorageSMB,
  CloudStorageB2,
  CloudStorageAmazonS3,
  CloudStorageWasabi,
  CloudStorageCloudflareR2,
  CloudStorageMinIO,
  CloudStorageMega,
  CloudStorageSeafile,
  CloudStorageBox,
  CloudStoragePCloud,
  CloudStorageYandex,
  CloudStorageZoho,
  CloudStorageProton
} CloudStorageKind;

/* A kind of storage as the Add Storage dialog offers it: the rclone
 * backend behind it, the labels of the server, user and password fields it
 * takes (nil for those it does not), and whether the user signs in to it
 * in the web browser.  Kinds in the same group are listed together.  Some
 * need a newer rclone than the first with their backend, written as
 * major * 1000000 + minor * 1000 + patch; 0 for any. */
typedef struct {
  CloudStorageKind kind;
  NSString *title;
  NSString *backend;
  NSString *serverLabel;
  NSString *userLabel;
  NSString *passwordLabel;
  BOOL signsIn;
  int group;
  unsigned long minimumRclone;
} CloudStorageKindInfo;

/* All kinds, in the order the dialog lists them. */
const CloudStorageKindInfo *CloudStorageKinds(NSUInteger *count);

const CloudStorageKindInfo *CloudStorageKindInfoFor(CloudStorageKind kind);

@interface CloudRCClient : NSObject {
  NSURL *_baseURL;
  NSString *_authorization;
}

/* ~/.config/rclone/gershwin-rc.plist, beside rclone's own configuration. */
+ (NSString *)defaultSettingsPath;

/* A client for the daemon the settings at path describe; nil when there is
 * no such file, which means Cloud Storage is turned off. */
+ (instancetype)clientWithSettingsAtPath:(NSString *)path;

- (instancetype)initWithURL:(NSURL *)url user:(NSString *)user password:(NSString *)password;

- (NSURL *)baseURL;

/* One remote control call: method is the call's path ("config/listremotes"),
 * params its JSON input.  Returns the decoded JSON answer, or nil and an
 * error. */
- (NSDictionary *)call:(NSString *)method
                params:(NSDictionary *)params
               timeout:(NSTimeInterval)timeout
                 error:(NSError **)error;

/* Whether the daemon answers at all, within a second. */
- (BOOL)isRunning;

/* The names of the storages set up so far, sorted. */
- (NSArray *)remotes:(NSError **)error;

/* The rclone backends the daemon has: a packaged rclone may lack some. */
- (NSSet *)backends:(NSError **)error;

/* The kinds (NSNumbers of CloudStorageKind, in the order of the dialog)
 * the installed rclone has, in a version that handles them right. */
- (NSArray *)availableKinds:(NSError **)error;

/* Whether name is usable for a new storage, or why not. */
- (BOOL)checkNewRemoteName:(NSString *)name error:(NSError **)error;

/* Whether server, as typed in the field of a storage of kind, is usable,
 * or why not. */
- (BOOL)checkServer:(NSString *)server ofKind:(CloudStorageKind)kind error:(NSError **)error;

/* Sets up a storage under name, or explains why the input is not usable.
 * settings are those a sign-in in the web browser gave (see CloudSignIn);
 * rclone's questions about them are answered with its own defaults. */
- (BOOL)addRemote:(NSString *)name
             kind:(CloudStorageKind)kind
           server:(NSString *)server
             user:(NSString *)user
         password:(NSString *)password
         settings:(NSDictionary *)settings
            error:(NSError **)error;

/* The same without a sign-in. */
- (BOOL)addRemote:(NSString *)name
             kind:(CloudStorageKind)kind
           server:(NSString *)server
             user:(NSString *)user
         password:(NSString *)password
            error:(NSError **)error;

- (BOOL)removeRemote:(NSString *)name error:(NSError **)error;

/* Lists the top of the storage, which is what tells whether the server,
 * user and password are right. */
- (BOOL)checkRemote:(NSString *)name error:(NSError **)error;

/* Storage name -> folder it is mounted on. */
- (NSDictionary *)mounts:(NSError **)error;
- (BOOL)mountRemote:(NSString *)name at:(NSString *)folder error:(NSError **)error;
- (BOOL)unmountFolder:(NSString *)folder error:(NSError **)error;

@end

/* Whether name can be the name of a storage: rclone takes letters, digits,
 * space and _ . + @ -, but not a leading space or hyphen. */
BOOL CloudRCIsValidRemoteName(NSString *name);

/* The rclone backend type and its parameters for a storage of this kind;
 * nil when the kind takes a server and server is empty. */
NSDictionary *CloudRCRemoteParameters(CloudStorageKind kind, NSString *server, NSString *user,
                                      NSString *password, NSString **type);
