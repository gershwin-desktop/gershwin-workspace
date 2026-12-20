/* FSNAlias.m - implementation of Alias records.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "FSNAlias.h"
#import "GWAliasSearch.h"

#include <sys/stat.h>
#include <string.h>

/* TLV tags from the alias format specification. */
#define TLV_END			0xFFFF
#define TLV_UNICODE_NAME	14
#define TLV_UNICODE_VOLUME	15
#define TLV_POSIX_PATH		18
#define TLV_VOLUME_POSIX_PATH	19

/* Bookmark (Finder 10.6 format) record type codes.
 * A bookmark is a header followed by a Table of Contents (TOC) that maps
 * numeric keys to data records; each data record is
 *   [length:4 LE][typecode:4 LE][payload:length], 4-byte aligned.
 * The data-record offset stored in the TOC is relative to the header size
 * (the data area base).  The 10.6 bookmark header is 16 bytes: the 4-byte
 * marker "book", the total size (LE), the version (0x10010000), and the
 * header size (16).  Immediately after the header comes a 4-byte TOC offset
 * field that points at the volume mount-point record's type field. */
#define BMK_TOC_MAGIC		0xFFFFFFFEu
#define BMK_STRING		0x0100u
#define BMK_ARRAY		0x0600u
#define BMK_URL			0x0900u

#define BMK_KEY_PATH		0x1004u  /* array of path components */
#define BMK_KEY_FILE_NAME	0x1020u  /* target file name */
#define BMK_KEY_VOLUME_PATH	0x2002u  /* volume mount path, e.g. "/" */
#define BMK_KEY_DISPLAY_NAME	0xF017u  /* display name */

/* Resolve one bookmark data item referenced by a TOC entry (relative offset).
 * Returns an NSString (string/URL) or an NSArray of NSString (array record),
 * or nil.  Autoreleased. */
static uint16_t readU16(const uint8_t *b, NSUInteger off);
static uint32_t readU32(const uint8_t *b, NSUInteger off);
static uint32_t readU32LE(const uint8_t *b, NSUInteger off);

/* Records a single resolve may visit.  Depth alone does not bound the
 * work: an array that lists itself k times costs k^depth visits. */
#define BMK_ITEM_BUDGET 4096

static id
fsnaResolveBookmarkItem(const uint8_t *b, NSUInteger len,
			NSUInteger hdrsize, NSUInteger relOff,
			unsigned depth, unsigned *budget)
{
  NSUInteger o = hdrsize + relOff;

  if (depth > 32 || *budget == 0)
    {
      return nil;
    }
  (*budget)--;
  if (o + 8 > len)
    {
      return nil;
    }
  uint32_t dlen = readU32LE(b, o);
  uint32_t tc = readU32LE(b, o + 4);
  uint32_t dtype = tc & 0xFFFFFF00u;
  const uint8_t *payload = b + o + 8;

  if (dlen > len || o + 8 + (NSUInteger)dlen > len)
    {
      return nil;
    }
  if (dtype == BMK_STRING)
    {
      return [[[NSString alloc] initWithBytes: payload
				       length: dlen
				     encoding: NSUTF8StringEncoding] autorelease];
    }
  else if (dtype == BMK_URL)
    {
      /* subtype 1 = absolute URL string. */
      if ((tc & 0xFFu) == 1)
	{
	  return [[[NSString alloc] initWithBytes: payload
					   length: dlen
					 encoding: NSUTF8StringEncoding]
		   autorelease];
	}
      return nil;
    }
  else if (dtype == BMK_ARRAY)
    {
      NSMutableArray *arr = [NSMutableArray array];
      uint32_t i;

      for (i = 0; i + 4 <= dlen; i += 4)
	{
	  uint32_t eo = readU32LE(payload, i);
	  id item = fsnaResolveBookmarkItem(b, len, hdrsize, eo, depth + 1,
					    budget);

	  if (item != nil)
	    {
	      [arr addObject: item];
	    }
	}
      return arr;
    }
  return nil;
}

static uint16_t
readU16(const uint8_t *b, NSUInteger off)
{
  return (uint16_t)((b[off] << 8) | b[off + 1]);
}

static uint32_t
readU32(const uint8_t *b, NSUInteger off)
{
  return ((uint32_t)b[off] << 24) | ((uint32_t)b[off + 1] << 16)
    | ((uint32_t)b[off + 2] << 8) | (uint32_t)b[off + 3];
}

/* Little-endian readers for the 10.6+ "book" bookmark data fork format. */
static uint32_t
readU32LE(const uint8_t *b, NSUInteger off)
{
  return (uint32_t)b[off] | ((uint32_t)b[off + 1] << 8)
    | ((uint32_t)b[off + 2] << 16) | ((uint32_t)b[off + 3] << 24);
}

/* A short name is in the Finder encoding, where a colon separates path
 * components, so a colon inside a name is stored as a slash. */
static NSString *
readPascalString(const uint8_t *b, NSUInteger off, NSUInteger fieldSize)
{
  NSUInteger len = MIN((NSUInteger)b[off], fieldSize - 1);
  NSString *name;

  if (len == 0)
    {
      return nil;
    }
  name = [[NSString alloc] initWithBytes: b + off + 1
				  length: len
				encoding: NSMacOSRomanStringEncoding];
  if (name == nil)
    {
      return nil;
    }
  return [[name autorelease] stringByReplacingOccurrencesOfString: @"/"
						       withString: @":"];
}

/* Tags 14 and 15: a character count, then the UTF-16 characters. */
static NSString *
readUnicodeTag(const uint8_t *b, NSUInteger off, NSUInteger tlen)
{
  NSUInteger count;

  if (tlen < 2)
    {
      return nil;
    }
  count = readU16(b, off);
  if (2 + count * 2 > tlen)
    {
      return nil;
    }
  return [[[NSString alloc] initWithBytes: b + off + 2
				   length: count * 2
				 encoding: NSUTF16BigEndianStringEncoding]
	   autorelease];
}

@implementation FSNAlias

+ (BOOL)isAliasData:(NSData *)data
{
  if (data == nil || [data length] < 8)
    {
      return NO;
    }
  const uint8_t *b = [data bytes];

  /* Bookmark records begin with "book" (10.6 "book"+"mark" magic block). */
  if (memcmp(b, "book", 4) == 0)
    {
      return YES;
    }
  /* Classic "alis" records.  The canonical macOS layout (kAliasVersionTwo)
   * starts with the record size, then a 4-byte userType of zero, then the
   * 2-byte header constant 0x0160, version and kind.  Our older output and
   * some writers put the literal "alis" at offset 4 (or 0).  Accept all. */
  if (memcmp(b, "alis", 4) == 0)
    {
      return YES;
    }
  if ([data length] >= 12 && memcmp(b + 4, "alis", 4) == 0)
    {
      return YES;
    }
  if ([data length] >= 10 && b[8] == 0x01 && b[9] == 0x60)
    {
      /* Canonical macOS "alis": header constant 0x0160 at offset 8. */
      return YES;
    }
  if ([data length] >= 10 && b[0] == 0 && b[1] == 0 && b[2] == 0 && b[3] == 0
      && readU16(b, 6) == 2)
    {
      /* macos-alias layout: zero prefix, record size (16-bit) at offset 4,
       * version 2 at offset 6, kind at offset 8. */
      return YES;
    }
  return NO;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _version = 2;
    }
  return self;
}

- (void)dealloc
{
  [_volumeName release];
  [_targetName release];
  [_posixPath release];
  [_volumeMountPoint release];
  [super dealloc];
}

 - (instancetype)_initWithBookmarkData:(NSData *)data
{
    const uint8_t *b = [data bytes];
  NSUInteger len = [data length];
  NSUInteger hdrsize;
  NSUInteger toc = NSNotFound;
  uint32_t count;
  NSUInteger e;
  uint32_t n;
  NSMutableDictionary *tocd;
  NSArray *components = nil;
  NSString *volPath = nil;
  NSString *name = nil;
  NSMutableString *path;
  NSNumber *offNum;
  unsigned budget = BMK_ITEM_BUDGET;

  self = [super init];
  if (self == nil)
    {
      return nil;
    }
  
  /* Header size: 10.6 places the 8-byte "book" "mark" marker at offsets 0
   * and 8, with the data-area base (header size) at offset 16.  Later
   * bookmarks store the total size at offset 4 and the header size at 12.
   * Each branch must not read its 4-byte field past the buffer: offset 16
   * needs len >= 20, offset 12 needs len >= 16.  A shorter buffer (8-19
   * bytes) is a truncated bookmark, not a shorter valid header, so it is
   * rejected rather than read out of bounds. */
  if (len >= 20 && memcmp(b + 8, "mark", 4) == 0)
    {
      hdrsize = readU32LE(b, 16);
    }
  else if (len >= 16)
    {
      hdrsize = readU32LE(b, 12);
    }
  else
    {
      [self release];
      return nil;
    }
  if (hdrsize == 0 || hdrsize + 8 > len)
    {
      [self release];
      return nil;
    }
  
  /* The TOC lives at the end of the file; scan backward for its magic, then
   * reject any match that does not look like a real TOC header. */
  for (NSUInteger i = len; i >= 4; i--)
    {
      if (readU32LE(b, i - 4) == BMK_TOC_MAGIC)
	{
	  if (i + 16 <= len)
	    {
	      /* TOC header: [magic][tocid][nexttoc][count]; count is at toc+12
	       * = (i-4)+12 = i+8. */
	      count = readU32LE(b, i + 8);
	      if (count > 0 && count < 512)
		{
		  toc = i - 4;
		  break;
		}
	    }
	}
    }
  if (toc == NSNotFound)
    {
      [self release];
      return nil;
    }
  count = readU32LE(b, toc + 12);
    if (count == 0 || count > 512)
    {
      [self release];
      return nil;
    }

  /* Collect key -> data-record offset. */
  tocd = [NSMutableDictionary dictionary];
  e = toc + 16;
  for (n = 0; n < count; n++, e += 12)
    {
      /* The count is the file's word; the entries must be in it too. */
      if (e + 12 > len)
	{
	  [self release];
	  return nil;
	}
      uint32_t key = readU32LE(b, e);
      uint32_t off = readU32LE(b, e + 4);

      [tocd setObject: [NSNumber numberWithUnsignedInt: off]
	       forKey: [NSNumber numberWithUnsignedInt: key]];
    }
  
  /* Target path: array of component strings (key 0x1004). */
  offNum = [tocd objectForKey:
	      [NSNumber numberWithUnsignedInt: BMK_KEY_PATH]];
  if (offNum != nil)
    {
      id item = fsnaResolveBookmarkItem(b, len, hdrsize,
					[offNum unsignedIntValue], 0, &budget);
      /* Only strings make a path; a nested array would be joined as its
       * description. */
      if ([item isKindOfClass: [NSArray class]])
	{
	  components = item;
	  for (id c in components)
	    {
	      if (![c isKindOfClass: [NSString class]])
		{
		  components = nil;
		  break;
		}
	    }
	}
    }
  /* Volume mount path (key 0x2002), e.g. "/" or "/Volumes/Foo". */
  offNum = [tocd objectForKey:
	      [NSNumber numberWithUnsignedInt: BMK_KEY_VOLUME_PATH]];
  if (offNum != nil)
    {
      volPath = fsnaResolveBookmarkItem(b, len, hdrsize,
					[offNum unsignedIntValue], 0, &budget);
      /* The record type is the file's choice: anything but a string is
       * ignored rather than sent string messages. */
      if (![volPath isKindOfClass: [NSString class]])
	{
	  volPath = nil;
	}
          }
  /* Display / file name (key 0xF017, else 0x1020). */
  offNum = [tocd objectForKey:
	      [NSNumber numberWithUnsignedInt: BMK_KEY_DISPLAY_NAME]];
  if (offNum == nil)
    {
      offNum = [tocd objectForKey:
		  [NSNumber numberWithUnsignedInt: BMK_KEY_FILE_NAME]];
    }
  if (offNum != nil)
    {
      name = fsnaResolveBookmarkItem(b, len, hdrsize,
				     [offNum unsignedIntValue], 0, &budget);
      if (![name isKindOfClass: [NSString class]])
	{
	  name = nil;
	}
          }

    if (components == nil || [components count] == 0)
    {
      [self release];
      return nil;
    }

    path = [NSMutableString string];
  if (volPath != nil && [volPath length] > 0)
    {
      [path appendString: volPath];
      if ([volPath characterAtIndex: [volPath length] - 1] != '/')
	{
	  [path appendString: @"/"];
	}
    }
  else
    {
      [path appendString: @"/"];
    }
    [path appendString: [components componentsJoinedByString: @"/"]];
  
  if ([path length] == 0)
    {
      [self release];
      return nil;
    }

  _posixPath = [path retain];
    _targetName = [[name length] ? name : [components lastObject] retain];
  _volumeMountPoint = [[volPath length] ? volPath : @"/" retain];
  _version = 3;
    return self;
}

- (instancetype)initWithData:(NSData *)data
{
  const uint8_t *b;
  NSUInteger len;
  NSUInteger headerLen;
  BOOL newCanon;
  BOOL oldCanon;
  self = [super init];

  if (self == nil)
    {
      return nil;
    }
  if (data == nil || [data length] < 8)
    {
      [self release];
      return nil;
    }
  b = [data bytes];
  len = [data length];

  /* Bookmarks (10.6 "book"+"mark" magic) are handled separately.
   * -_initWithBookmarkData: follows the same failure convention as this
   * method: on rejection it releases self and returns nil.  Releasing
   * self again here on top of that would message an already-deallocated
   * instance, so its result is simply propagated. */
  if (memcmp(b, "book", 4) == 0)
    {
      return [self _initWithBookmarkData: data];
    }

  if ([[self class] isAliasData: data] == NO)
    {
      goto fail;
    }

  /* Three classic "alis" layouts are accepted:
   *  - new canonical (macOS): recordSize@0, userType@4=0, header 0x0160@8,
   *    version@10, kind@12, volumeName@14, fileName@54, TLVs@114;
   *  - our older output: "alis"@4, version@8, volumeName@12, fileName@56,
   *    TLVs@150;
   *  - legacy "alis"@0: version@6, volumeName@10, fileName@50, TLVs@150. */
  newCanon = (len >= 10 && b[8] == 0x01 && b[9] == 0x60);
  oldCanon = (len >= 8 && memcmp(b + 4, "alis", 4) == 0);

  if (newCanon)
    {
      _version = readU16(b, 10);
      headerLen = 114;
    }
  else if (oldCanon)
    {
      _version = readU16(b, 8);
      headerLen = (_version == 3) ? 54 : 150;
    }
  else
    {
      _version = readU16(b, 6);
      headerLen = (_version == 3) ? 54 : 150;
    }

  if (_version == 2)
    {
      /* ok */
    }
  else if (_version == 3)
    {
      /* ok */
    }
  else
    {
      goto fail;
    }
  if (len < headerLen)
    {
      goto fail;
    }

  if (_version == 3)
    {
      _isDirectory = (readU16(b, oldCanon ? 10 : 8) == 1);
      _targetCNID = readU32(b, 28);
    }
  else if (newCanon)
    {
      _isDirectory = (readU16(b, 12) == 1);
      _volumeName = [readPascalString(b, 14, 32) retain];
      _targetName = [readPascalString(b, 54, 32) retain];
      _targetCNID = readU32(b, 86);
    }
  else if (oldCanon)
    {
      _isDirectory = (readU16(b, 10) == 1);
      _volumeName = [readPascalString(b, 12, 28) retain];
      _targetName = [readPascalString(b, 56, 64) retain];
      _targetCNID = readU32(b, 114);
    }
  else
    {
      _isDirectory = (readU16(b, 8) == 1);
      _volumeName = [readPascalString(b, 10, 28) retain];
      _targetName = [readPascalString(b, 50, 64) retain];
      _targetCNID = readU32(b, 114);
      _parentCNID = readU32(b, 46);
    }

  /* Tag-length-value data; odd lengths are followed by a pad byte. */
  {
    NSUInteger off = headerLen;

    while (off + 4 <= len)
      {
	uint16_t tag = readU16(b, off);
	uint16_t tlen = readU16(b, off + 2);
	NSUInteger valueOff = off + 4;

	if (tag == TLV_END)
	  {
	    break;
	  }
	if (valueOff + tlen > len)
	  {
	    break;
	  }
	switch (tag)
	  {
	    case TLV_POSIX_PATH:
	      DESTROY(_posixPath);
	      _posixPath = [[NSString alloc] initWithBytes: b + valueOff
						    length: tlen
						  encoding:NSUTF8StringEncoding];
	      break;
	    case TLV_VOLUME_POSIX_PATH:
	      DESTROY(_volumeMountPoint);
	      _volumeMountPoint = [[NSString alloc]
				    initWithBytes: b + valueOff
					   length: tlen
					 encoding:NSUTF8StringEncoding];
	      break;
	    /* The long names win: the short ones are cut to their fields and
	     * lose what the Finder encoding cannot hold. */
	    case TLV_UNICODE_NAME:
	      {
		NSString *name = readUnicodeTag(b, valueOff, tlen);

		if (name != nil)
		  {
		    ASSIGN(_targetName, name);
		  }
	      }
	      break;
	    case TLV_UNICODE_VOLUME:
	      {
		NSString *name = readUnicodeTag(b, valueOff, tlen);

		if (name != nil)
		  {
		    ASSIGN(_volumeName, name);
		  }
	      }
	      break;
	    default:
	      break;
	  }
	off = valueOff + tlen + (tlen % 2);
      }
  }

  /* The Finder stores TLV 18 (POSIX path) relative to the volume mount point
   * and TLV 19 carries the mount point: no leading slash on the startup
   * volume, a leading slash on any other.  Reassemble the absolute path so
   * callers get a usable POSIX path.  Records of the older writer hold an
   * absolute path that already starts with the mount point; they are kept. */
  if (_posixPath != nil && [_volumeMountPoint length] > 0
      && ([_posixPath hasPrefix: @"/"] == NO
	  || ([_volumeMountPoint isEqualToString: @"/"] == NO
	      && [_posixPath hasPrefix: [_volumeMountPoint
				       stringByAppendingString: @"/"]] == NO)))
    {
      NSString *abs;
      if ([_volumeMountPoint isEqualToString: @"/"])
	{
	  abs = [@"/" stringByAppendingString: _posixPath];
	}
      else
	{
	  abs = [_volumeMountPoint stringByAppendingPathComponent: _posixPath];
	}
      DESTROY(_posixPath);
      _posixPath = [abs retain];
    }
  /* Without a mount point the form of the path tells the volume: only the
   * startup volume's paths lack the leading slash. */
  else if (_posixPath != nil && [_volumeMountPoint length] == 0
	   && [_posixPath hasPrefix: @"/"] == NO)
    {
      ASSIGN(_posixPath, [@"/" stringByAppendingString: _posixPath]);
    }

  return self;

fail:
  [self release];
  return nil;
}

/* (T-041) Resolution is GWCore's own: the original at its path, else, with
 * an identity recorded, the bounded search of S-ALIAS-101 that GWAlias uses
 * too.  The search walked every folder up the path in full before, each
 * subtree again from every ancestor, following links. */
- (NSString *)resolvePath
{
  struct stat st;

  if (_posixPath == nil)
    {
      return nil;
    }
  if (lstat([_posixPath fileSystemRepresentation], &st) == 0)
    {
      /* With no identity the path is all there is (spec section 9); with
       * one, an item of another identity at the path is an imposter. */
      if (_targetCNID == 0 || (uint32_t)st.st_ino == _targetCNID)
	{
	  return _posixPath;
	}
    }
  /* Path first (spec section 10): without an identity nothing tells the
   * original from another item of the same name. */
  if (_targetCNID == 0)
    {
      return nil;
    }
  return GWAliasFindMovedItem(_posixPath, nil, _targetCNID, _isDirectory);
}

- (int)version
{
  return _version;
}

- (BOOL)isDirectory
{
  return _isDirectory;
}

- (NSString *)volumeName
{
  return _volumeName;
}

- (NSString *)targetName
{
  return _targetName;
}

- (NSString *)posixPath
{
  return _posixPath;
}

- (NSString *)volumeMountPoint
{
  return _volumeMountPoint;
}

- (uint32_t)targetCNID
{
  return _targetCNID;
}

- (uint32_t)parentCNID
{
  return _parentCNID;
}

@end
