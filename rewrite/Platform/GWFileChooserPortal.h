/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The FileChooser portal on the session bus (S-PLAT-720 to S-PLAT-725),
 * for programs that ask for file panels only that way, such as sandboxed
 * ones.  Written from the published description of the
 * org.freedesktop.portal.FileChooser and org.freedesktop.portal.Request
 * interfaces.  It owns org.freedesktop.portal.Desktop when nobody else
 * does and answers only OpenFile, SaveFile, SaveFiles, the Close of its
 * requests and the interface's version property.  The panels are those of
 * the file panel service (GWFilePanelServer.h): the same presenter shows
 * them.  Nothing in the desktop depends on it. */

#ifndef GW_FILE_CHOOSER_PORTAL_H
#define GW_FILE_CHOOSER_PORTAL_H

#import "GWFilePanelServer.h"

extern NSString *const GWPortalBusName;
extern NSString *const GWPortalObjectPath;
/* The FileChooser interface version answered. */
extern const unsigned GWFileChooserPortalVersion;

/* S-PLAT-722: a file:// URI of an absolute path, its bytes outside the
 * unreserved characters and "/" percent-escaped. */
NSString *GWFileURIFromPath(NSString *path);

/* S-PLAT-721: the file panel request (GWFilePanelProtocol.h) of a
 * FileChooser call.  method is OpenFile, SaveFile or SaveFiles; options
 * are the call's options as decoded values: strings, NSNumbers, NSData for
 * byte strings (with their trailing NUL), NSArray for arrays and structs.
 * nil for another method. */
NSDictionary *GWFilePanelRequestFromPortal(NSString *method, NSString *parentWindow,
                                           NSString *title, NSDictionary *options,
                                           NSString *requestID);

/* S-PLAT-722: what goes into the Response signal for a reply of the file
 * panel service: the response code through response (0 chosen, 1
 * cancelled) and the results: "uris" (NSArray of URIs, empty when
 * cancelled but always there), "choices" (NSArray
 * of [id, value]), "current_filter" (the filter in the portal's shape). */
NSDictionary *GWPortalResultsFromReply(NSDictionary *reply, NSString *method, NSDictionary *options,
                                       NSDictionary *request, unsigned *response);

@interface GWFileChooserPortal : NSObject
- (instancetype)initWithPresenter:(id<GWFilePanelPresenter>)presenter;
/* S-PLAT-720: connects to the bus at address (nil: the session's own) and
 * serves the portal.  NO without a bus or when another process owns the
 * name; that process keeps it. */
- (BOOL)registerAtAddress:(NSString *)address;
/* Closes the panels of waiting requests and gives up the name. */
- (void)unregister;
@end

#endif
