/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-NET-111: the pictures of the Network window's entries.  A server wears
 * the picture of the device it is (a computer, a file server, a printer),
 * a workgroup the network globe, a share the share point folder; none of
 * them a document. */

#import <AppKit/AppKit.h>
#import <GWPlatform/GWNetwork.h>

/* The side the pictures are drawn at; views scale them down. */
static const CGFloat GWNetworkPictureSide = 128;

/* The picture of an entry, a new image each call, never nil. */
NSImage *GWNetworkPicture(GWNetworkEntryKind kind, GWNetworkDeviceKind device);

/* The same as TIFF data, for the entry folder's own picture. */
NSData *GWNetworkPictureData(GWNetworkEntryKind kind, GWNetworkDeviceKind device);

/* What the picture of an entry shows, as the test protocol names it:
 * "computer", "fileServer", "printer", "networkFolder", "sharePoint". */
NSString *GWNetworkPictureKind(GWNetworkEntryKind kind, GWNetworkDeviceKind device);
