/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The interface of WSDiscoveryProbe.m (reused from the shipping
 * application, see rewrite/REUSE.txt): the WS-Discovery probe and the
 * metadata exchange that name the Windows hosts of the network
 * (S-NET-003, S-NET-006).  The probe blocks for its timeout, so it runs on
 * the discovery thread.  Not installed. */

#import <Foundation/Foundation.h>

@interface WSDiscoveryProbe : NSObject

+ (NSString *)probeXML;
+ (NSString *)probeXMLWithMessageID:(NSString *)messageID;
+ (NSString *)metadataRequestXMLForEndpoint:(NSString *)endpoint;

/* The text of the first element with that local name at or after start. */
+ (NSString *)xmlTextForLocalName:(NSString *)localName
                            inXML:(NSString *)xml
                             from:(NSUInteger)start;

/* Dictionaries with "endpoint", "xaddrs" and "types". */
+ (NSArray *)parseProbeMatchesXML:(NSString *)xml;

/* "name" and "workgroup" of the host relationship; nil without one. */
+ (NSDictionary *)parseMetadataXML:(NSString *)xml;

/* The computers that answered: dictionaries with "address", "endpoint"
 * and, when the metadata exchange worked, "name" and "workgroup". */
+ (NSArray *)probeComputerDevicesWithTimeout:(NSTimeInterval)seconds;

@end
