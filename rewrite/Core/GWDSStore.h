/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The per-folder store file (.DS_Store): a buddy-allocated file that holds
 * one B-tree of records, each record keyed by an item name and a
 * four-character code.  Written from the public description of the format.
 *
 * Records are kept as their raw value bytes, so records of codes this
 * application does not know are carried forward byte for byte (S-VIEW-328,
 * Q-A-0031), and a record is patched in place where the format allows it
 * (S-VIEW-037).  The file written puts the allocator's root block at 0x1000,
 * the tree's superblock at 0x40, and sizes every node to its content, as
 * Finder does (Q-A-0017 to Q-A-0022). */

#import <Foundation/Foundation.h>

@interface GWDSRecord : NSObject
- (instancetype)initWithName:(NSString *)name
                        code:(NSString *)code
                        type:(NSString *)type
                       value:(NSData *)value;
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly, copy) NSString *code;
@property (nonatomic, readonly, copy) NSString *type;
/* The bytes after the type code, length words of blob and ustr included. */
@property (nonatomic, readonly, copy) NSData *value;
/* The payload of a blob record without its length word, else nil. */
- (NSData *)blob;
@end

@interface GWDSStore : NSObject

/* The store at path; an empty store when there is no file.  nil when the
 * file exists but cannot be read or is no store: it is then never replaced. */
+ (instancetype)storeAtPath:(NSString *)path;
/* nil when data is not a store. */
- (instancetype)initWithData:(NSData *)data;
- (instancetype)init;

/* In the order of the file: by name ignoring case, then by code. */
@property (nonatomic, readonly) NSArray *records;
@property (nonatomic, readonly, getter=isEmpty) BOOL empty;
- (NSSet *)names;

- (GWDSRecord *)recordForName:(NSString *)name code:(NSString *)code;
- (void)setRecord:(GWDSRecord *)record;
/* Removes the records of name whose code is in codes, all when codes is nil. */
- (void)removeRecordsForName:(NSString *)name codes:(NSSet *)codes;

/* Typed access to the record types the views use. */
- (NSDictionary *)plistForName:(NSString *)name code:(NSString *)code;
- (void)setPlist:(NSDictionary *)plist forName:(NSString *)name code:(NSString *)code;
/* A ustr record (a comment, a trash origin): nil for another type. */
- (NSString *)stringForName:(NSString *)name code:(NSString *)code;
- (void)setString:(NSString *)value forName:(NSString *)name code:(NSString *)code;
- (NSString *)typeCodeForName:(NSString *)name code:(NSString *)code;
- (void)setTypeCode:(NSString *)value forName:(NSString *)name code:(NSString *)code;
/* An icon position (Iloc) in store coordinates: origin top left, y down. */
- (BOOL)getIconLocation:(NSPoint *)point forName:(NSString *)name;
- (void)setIconLocation:(NSPoint)point forName:(NSString *)name;

- (NSData *)fileData;
/* Writes through a temporary file, so a reader never sees half a store. */
- (BOOL)writeToPath:(NSString *)path;

@end
