/* FSNAlias.h - Alias records for Finder interoperability (issue #71:
 * Support Aliases for interoperability).
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 *
 * An Alias is a small binary record ("alis") holding enough metadata about
 * a target file - POSIX path, volume, name, and a stable identifier - that
 * the target can still be found after it has been moved or renamed.
 * Unlike a symlink it survives moves of source or target.
 *
 * This is the one reader of alias records in GWCore; GWAlias writes them.
 * Two on-disk forms are read:
 *   - the classic big-endian "alis" record (versions 2 and 3) with tagged
 *     TLV data, documented in akrieger/mac_alias docs/alias_fmt.rst;
 *   - the 10.6 "bookmark" stored in the data fork, a little-endian record
 *     resolved by the Finder without needing a CNID or volume UUID.
 */

#ifndef _FSNALIAS_H_
#define _FSNALIAS_H_

#import <Foundation/Foundation.h>

@interface FSNAlias : NSObject
{
@private
  int		_version;
  BOOL		_isDirectory;
  NSString	*_volumeName;
  NSString	*_targetName;
  NSString	*_posixPath;
  NSString	*_volumeMountPoint;
  uint32_t	_targetCNID;
  uint32_t	_parentCNID;
}

/* YES if the data starts with a valid alias record header (classic "alis"
 * or a 10.6 "book" bookmark). */
+ (BOOL)isAliasData:(NSData *)data;

/* Parse an alias record; returns nil for malformed data. */
- (instancetype)initWithData:(NSData *)data;

/* Try to locate the target.  Prefers the recorded POSIX path (guarded by
 * the stored inode when present), then searches below the deepest existing
 * ancestor directory for the recorded inode. */
- (NSString *)resolvePath;

- (int)version;
- (BOOL)isDirectory;
- (NSString *)volumeName;
- (NSString *)targetName;
- (NSString *)posixPath;
- (NSString *)volumeMountPoint;
- (uint32_t)targetCNID;
- (uint32_t)parentCNID;

@end

#endif /* _FSNALIAS_H_ */
