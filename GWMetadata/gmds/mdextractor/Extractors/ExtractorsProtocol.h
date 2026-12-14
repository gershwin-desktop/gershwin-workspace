/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * The contract between mdextractor and its extractor bundles, shared so
 * that both sides compile against one declaration.
 */

#ifndef EXTRACTORS_PROTOCOL_H
#define EXTRACTORS_PROTOCOL_H

#include <Foundation/Foundation.h>

/* What an extractor may call back on the mdextractor that loaded it. */
@protocol GMDSExtractorProtocol

- (BOOL)setMetadata:(NSDictionary *)mddict forPath:(NSString *)path withID:(int)path_id;

@end

/* What every extractor bundle's principal class implements. */
@protocol ExtractorsProtocol

- (id)initForExtractor:(id)extr;

- (NSArray *)pathExtensions;

- (BOOL)canExtractFromFileType:(NSString *)type
                 withExtension:(NSString *)ext
                    attributes:(NSDictionary *)attributes
                      testData:(NSData *)testdata;

- (BOOL)extractMetadataAtPath:(NSString *)path
                       withID:(int)path_id
                   attributes:(NSDictionary *)attributes;

@end

#endif // EXTRACTORS_PROTOCOL_H
