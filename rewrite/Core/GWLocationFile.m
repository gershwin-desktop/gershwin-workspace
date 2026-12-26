/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLocationFile.h"
#import "GWAlias.h"

/* Room for a number and the extension within a 255 byte name. */
static const NSUInteger NameLimit = 200;
/* The id older Finders give the url resource of a location file. */
static const int16_t URLResourceID = 256;

/* Extension and the Finder file type for a scheme; anything else is a
 * generic internet location. */
static NSArray *KindForScheme(NSString *scheme)
{
  NSDictionary *kinds = @{
    @"http" : @[ @"webloc", @"ilht" ],
    @"https" : @[ @"webloc", @"ilht" ],
    @"ftp" : @[ @"ftploc", @"ilft" ],
    @"afp" : @[ @"afploc", @"ilaf" ],
    @"mailto" : @[ @"mailloc", @"ilma" ],
    @"news" : @[ @"newsloc", @"ilnw" ]
  };
  return [kinds objectForKey:[scheme lowercaseString]] ?: @[ @"inetloc", @"ilge" ];
}

/* The scheme of an absolute link, else nil. */
static NSString *SchemeOf(NSString *url)
{
  NSRange colon = [url rangeOfString:@":"];
  if (colon.location == NSNotFound || colon.location == 0) {
    return nil;
  }
  NSString *scheme = [url substringToIndex:colon.location];
  NSMutableCharacterSet *allowed = [NSMutableCharacterSet alphanumericCharacterSet];
  [allowed addCharactersInString:@"+-."];
  if ([[scheme stringByTrimmingCharactersInSet:allowed] length] > 0 ||
      ![[NSCharacterSet letterCharacterSet] characterIsMember:[scheme characterAtIndex:0]]) {
    return nil;
  }
  return scheme;
}

/* The extensions of the files that hold a link; anything else is not
 * read when opened. */
static BOOL NamesLocationFile(NSString *path)
{
  NSSet *extensions = [NSSet setWithObjects:@"webloc", @"inetloc", @"ftploc", @"afploc", @"mailloc",
                                            @"newsloc", @"fileloc", @"url", nil];
  return [extensions containsObject:[[path pathExtension] lowercaseString]];
}

/* A location file is a few hundred bytes; a large one is something else. */
static const unsigned long long LocationFileLimit = 64 * 1024;

/* The URL key of the InternetShortcut group, the form other systems write;
 * keys and the group name are compared without case, as they read them. */
static NSString *ShortcutLink(NSString *text)
{
  BOOL inGroup = NO;
  for (NSString *raw in
       [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
    NSString *line = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([line hasPrefix:@"["]) {
      inGroup = [[line lowercaseString] isEqualToString:@"[internetshortcut]"];
      continue;
    }
    NSRange equals = [line rangeOfString:@"="];
    if (inGroup && equals.location != NSNotFound &&
        [[[[line substringToIndex:equals.location]
            stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
            lowercaseString] isEqualToString:@"url"]) {
      return [line substringFromIndex:NSMaxRange(equals)];
    }
  }
  return nil;
}

static NSString *XMLEscaped(NSString *text)
{
  NSMutableString *escaped = [text mutableCopy];
  [escaped replaceOccurrencesOfString:@"&"
                           withString:@"&amp;"
                              options:0
                                range:NSMakeRange(0, [escaped length])];
  [escaped replaceOccurrencesOfString:@"<"
                           withString:@"&lt;"
                              options:0
                                range:NSMakeRange(0, [escaped length])];
  [escaped replaceOccurrencesOfString:@">"
                           withString:@"&gt;"
                              options:0
                                range:NSMakeRange(0, [escaped length])];
  return escaped;
}

@implementation GWLocationFile

+ (NSString *)fileNameForURL:(NSString *)url
{
  url = [url stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  NSString *scheme = SchemeOf(url);
  /* A link holds no blanks; text that does is words, not a link. */
  if (scheme == nil ||
      [url rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location !=
          NSNotFound) {
    return nil;
  }
  NSString *rest = [url substringFromIndex:[scheme length] + 1];
  while ([rest hasPrefix:@"/"]) {
    rest = [rest substringFromIndex:1];
  }
  while ([rest hasSuffix:@"/"]) {
    rest = [rest substringToIndex:[rest length] - 1];
  }
  /* A name never holds a path separator (S-CORE-092). */
  NSString *name = [rest stringByReplacingOccurrencesOfString:@"/" withString:@":"];
  if ([name length] == 0 || [name isEqualToString:@"."] || [name isEqualToString:@".."]) {
    return nil;
  }
  if ([name length] > NameLimit) {
    name = [name substringToIndex:NameLimit];
  }
  return [name stringByAppendingPathExtension:[KindForScheme(scheme) objectAtIndex:0]];
}

+ (NSData *)contentsForURL:(NSString *)url
{
  NSString *text = [NSString stringWithFormat:@"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
                                              @"<plist version=\"1.0\">\n"
                                              @"<dict>\n"
                                              @"\t<key>URL</key>\n"
                                              @"\t<string>%@</string>\n"
                                              @"</dict>\n"
                                              @"</plist>\n",
                                              XMLEscaped(url)];
  return [text dataUsingEncoding:NSUTF8StringEncoding];
}

+ (NSString *)linkInContents:(NSData *)contents resourceFork:(NSData *)fork
{
  NSString *link = nil;
  if ([contents length] > 0) {
    id plist = [NSPropertyListSerialization propertyListFromData:contents
                                                mutabilityOption:NSPropertyListImmutable
                                                          format:NULL
                                                errorDescription:NULL];
    if ([plist isKindOfClass:[NSDictionary class]]) {
      link = [plist objectForKey:@"URL"];
    }
    else {
      NSString *text = [[NSString alloc] initWithData:contents encoding:NSUTF8StringEncoding];
      link = ShortcutLink(
          text ?: [[NSString alloc] initWithData:contents encoding:NSISOLatin1StringEncoding]);
    }
  }
  else if (fork != nil) {
    NSData *resource = [GWAlias resourceOfType:"url " resourceID:URLResourceID inResourceFork:fork];
    link = resource != nil ? [[NSString alloc] initWithData:resource encoding:NSUTF8StringEncoding]
                           : nil;
  }
  if (![link isKindOfClass:[NSString class]]) {
    return nil;
  }
  link = [link stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  return SchemeOf(link) != nil ? link : nil;
}

+ (NSString *)linkOfFileAtPath:(NSString *)path
{
  if (!NamesLocationFile(path)) {
    return nil;
  }
  NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:path
                                                                              error:NULL];
  if (![[attributes fileType] isEqualToString:NSFileTypeRegular] ||
      [attributes fileSize] > LocationFileLimit) {
    return nil;
  }
  NSData *contents = [NSData dataWithContentsOfFile:path];
  return [self linkInContents:contents
                 resourceFork:[contents length] == 0 ? [GWAlias resourceForkAtPath:path] : nil];
}

+ (NSString *)freePathForName:(NSString *)name inFolder:(NSString *)folder
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *base = [name stringByDeletingPathExtension];
  NSString *extension = [name pathExtension];
  NSString *path = [folder stringByAppendingPathComponent:name];
  for (NSUInteger number = 2; [files fileExistsAtPath:path]; number++) {
    NSString *numbered = [NSString stringWithFormat:@"%@ %lu", base, (unsigned long)number];
    path =
        [folder stringByAppendingPathComponent:[numbered stringByAppendingPathExtension:extension]];
  }
  return path;
}

+ (NSString *)writeLocationForURL:(NSString *)url
                         inFolder:(NSString *)folder
                            error:(NSString **)error
{
  url = [url stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  NSString *name = [self fileNameForURL:url];
  if (name == nil) {
    if (error != NULL) {
      *error = @"only an absolute link becomes a location file";
    }
    return nil;
  }
  NSString *path = [self freePathForName:name inFolder:folder];
  if (![[self contentsForURL:url] writeToFile:path atomically:YES]) {
    if (error != NULL) {
      *error = @"the location file cannot be written";
    }
    return nil;
  }
  NSMutableData *finderInfo = [NSMutableData dataWithLength:32];
  NSString *type = [KindForScheme(SchemeOf(url)) objectAtIndex:1];
  [finderInfo replaceBytesInRange:NSMakeRange(0, 4) withBytes:[type UTF8String]];
  [finderInfo replaceBytesInRange:NSMakeRange(4, 4) withBytes:"MACS"];
  NSData *fork = [GWAlias resourceForkWithType:"url "
                                    resourceID:URLResourceID
                                          data:[url dataUsingEncoding:NSUTF8StringEncoding]];
  /* Without the classic parts the file still works here, so a volume that
   * refuses them costs nothing but the older Finders. */
  [GWAlias storeFinderInfo:finderInfo resourceFork:fork atPath:path useSidecar:NO error:NULL];
  return path;
}

@end
