/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The server side of the file panel service (S-PLAT-710 to S-PLAT-717).
 * Requests arrive over Distributed Objects on a few threads of their own,
 * so that one program waiting for its panel never holds up another
 * program's request nor the main thread.  The panels themselves are shown
 * by a presenter on the main thread, one panel per request. */

#ifndef GW_FILE_PANEL_SERVER_H
#define GW_FILE_PANEL_SERVER_H

#import "GWFilePanelProtocol.h"

/* S-PLAT-711: the request with every key of the protocol that has the
 * documented type, the rest left out; ConfirmOverwrite is filled in for
 * Save.  nil when RequestID or Mode is missing or Mode is unknown. */
NSDictionary *GWFilePanelNormalizedRequest(id request);

/* S-PLAT-716: the normalized request with the patterns of its MIME types
 * added from the system's table, as the presenter gets it.  Reads that
 * table the first time: not for the main thread. */
NSDictionary *GWFilePanelPreparedRequest(id request);

/* S-PLAT-712: the reply a caller gets: Result is "OK" only with at least
 * one absolute path, otherwise the reply is a plain Cancel. */
NSDictionary *GWFilePanelNormalizedReply(id reply);

/* The server name: GAD_FILEPANEL_SERVER_NAME of environment when set and
 * not empty, else GWFilePanelServerName. */
NSString *GWFilePanelServerNameIn(NSDictionary *environment);

/* S-PLAT-716: the extensions of each MIME type in the text of a
 * mime.types file ("type ext ext ..." lines, # comments). */
NSDictionary *GWMIMEExtensionsFromText(NSString *text);

/* S-PLAT-716: the filters with the patterns of their MIME types added
 * ("*.ext" for each extension extensionsByType knows; "type/" plus a star names every
 * type with that prefix), each pattern once. */
NSArray *GWFilePanelResolvedFilters(NSArray *filters, NSDictionary *extensionsByType);

/* S-PLAT-716: whether a file name passes a filter: one of its Patterns
 * matches (shell globs with *, ? and [...], letter case ignored), or the
 * filter has no patterns at all. */
BOOL GWFilePanelNameMatchesFilter(NSString *name, NSDictionary *filter);

/* What shows the panels, on the main thread. */
@protocol GWFilePanelPresenter <NSObject>
/* Shows a panel for a normalized request and calls finish once, on the
 * main thread, with the reply. */
- (void)presentFilePanel:(NSDictionary *)request finish:(void (^)(NSDictionary *reply))finish;
/* Closes the panel of the request if it is shown; its finish is then
 * called with Cancel. */
- (void)dismissFilePanel:(NSString *)requestID;
@end

@interface GWFilePanelServer : NSObject <GWFilePanelServer>
- (instancetype)initWithPresenter:(id<GWFilePanelPresenter>)presenter;
/* S-PLAT-710: vends the server under name and starts serving.  NO when
 * the name is taken: the other holder keeps it. */
- (BOOL)vendWithName:(NSString *)name;
/* Gives up the name; requests still waiting get Cancel. */
- (void)stop;
@end

#endif
