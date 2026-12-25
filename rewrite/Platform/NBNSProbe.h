/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The interface of NBNSProbe.m (reused from the shipping application, see
 * rewrite/REUSE.txt): the NetBIOS name service queries of RFC 1001/1002
 * that find SMB hosts which do not announce over mDNS (S-NET-003).  Every
 * call blocks for up to its timeout, so it runs on the discovery thread
 * (S-NET-001).  Not installed. */

#import <Foundation/Foundation.h>

@interface NBNSProbe : NSObject

/* The 32-character first-level encoding of name with the suffix byte. */
+ (NSString *)firstLevelEncodedName:(NSString *)name suffix:(uint8_t)suffix;

/* A whole question packet: header, encoded name, type and class IN. */
+ (NSData *)nmbQuestionPacket:(NSString *)name
                       suffix:(uint8_t)suffix
                        qtype:(uint16_t)qtype
                        flags:(uint16_t)flags;

/* A node status answer: "names" (dictionaries with "name", "type",
 * "group") and "mac" when the host sent one; nil for anything else. */
+ (NSDictionary *)parseNodeStatusData:(NSData *)packet;

/* What a node status answer says of the host: "name" (its own name),
 * "workgroup" (its workgroup or domain) and "server" (YES when it offers
 * file sharing); nil when it names no host. */
+ (NSDictionary *)summaryOfNodeStatus:(NSDictionary *)status;

/* The node status of the host at ip, nil on timeout. */
+ (NSDictionary *)nodeStatusOfHost:(NSString *)ip timeout:(NSTimeInterval)seconds;

/* The addresses that answer a broadcast query for the wildcard name. */
+ (NSArray *)broadcastQueriedHostsWithTimeout:(NSTimeInterval)seconds;

/* This machine's IPv4 addresses, loopback left out (S-NET-008). */
+ (NSArray *)localIPv4Addresses;
+ (BOOL)isLocalIPv4Address:(NSString *)ip;

@end
