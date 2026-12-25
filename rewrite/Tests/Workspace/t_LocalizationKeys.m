/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Every key the sources of a part name (application, GWCore, GWPlatform,
 * extensions) is in that part's English and German Localizable.strings,
 * neither file holds a key no source names, every German string is
 * translated, and each translation keeps the placeholders of its key
 * (S-SHELL-400, S-SHELL-401).  "make update-strings" in rewrite/ brings the files
 * up to date; this test tells when that was forgotten. */

#import "Testing.h"
#import <Foundation/Foundation.h>

/* The text of the string literal that starts at index (at its "@"), with
 * its escapes resolved, and the index after it; nil if none starts there. */
static NSString *OneLiteral(NSString *text, NSUInteger *index)
{
  NSUInteger i = *index;
  NSUInteger length = [text length];
  NSMutableString *value = [NSMutableString string];
  if (i + 1 >= length || [text characterAtIndex:i] != '@' || [text characterAtIndex:i + 1] != '"') {
    return nil;
  }
  for (i += 2; i < length; i++) {
    unichar c = [text characterAtIndex:i];
    if (c == '"') {
      *index = i + 1;
      return value;
    }
    if (c == '\\' && i + 1 < length) {
      unichar next = [text characterAtIndex:++i];
      switch (next) {
        case 'n':
          c = '\n';
          break;
        case 't':
          c = '\t';
          break;
        case 'u':
        case 'U': {
          /* A universal character name, as the compiler reads it. */
          unsigned code = 0;
          NSScanner *scanner = [NSScanner
              scannerWithString:[text
                                    substringWithRange:NSMakeRange(i + 1, MIN(4, length - i - 1))]];
          [scanner scanHexInt:&code];
          c = (unichar)code;
          i += 4;
          break;
        }
        default:
          c = next;
          break;
      }
    }
    [value appendFormat:@"%C", c];
  }
  return nil;
}

static NSUInteger SkipSpace(NSString *text, NSUInteger i);

/* A run of adjacent literals, which the compiler joins into one. */
static NSString *Literal(NSString *text, NSUInteger *index)
{
  NSString *first = OneLiteral(text, index);
  NSMutableString *value = first != nil ? [NSMutableString stringWithString:first] : nil;
  while (value != nil) {
    NSUInteger next = SkipSpace(text, *index);
    NSString *more = OneLiteral(text, &next);
    if (more == nil) {
      break;
    }
    [value appendString:more];
    *index = next;
  }
  return value;
}

static NSUInteger SkipSpace(NSString *text, NSUInteger i)
{
  NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  while (i < [text length] && [space characterIsMember:[text characterAtIndex:i]]) {
    i++;
  }
  return i;
}

/* The keys the sources of dir name; a use that is not two literals goes
 * into malformed as "file: text". */
static NSSet *KeysOfPart(NSString *dir, NSMutableArray *malformed)
{
  NSMutableSet *keys = [NSMutableSet set];
  NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL];
  NSArray *macros = [NSArray arrayWithObjects:@"GWLocalized(", @"GWLocalizedNoop(", nil];
  NSUInteger n, m;
  for (n = 0; n < [names count]; n++) {
    NSString *name = [names objectAtIndex:n];
    NSString *text;
    if (![[name pathExtension] isEqualToString:@"m"]) {
      continue;
    }
    text = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:name]
                                     encoding:NSUTF8StringEncoding
                                        error:NULL];
    for (m = 0; m < [macros count]; m++) {
      NSString *macro = [macros objectAtIndex:m];
      NSRange found = [text rangeOfString:macro];
      while (found.location != NSNotFound) {
        NSUInteger i = SkipSpace(text, NSMaxRange(found));
        NSString *key = Literal(text, &i);
        NSString *comment = nil;
        i = SkipSpace(text, i);
        if (key != nil && i < [text length] && [text characterAtIndex:i] == ',') {
          i = SkipSpace(text, i + 1);
          comment = Literal(text, &i);
          i = SkipSpace(text, i);
        }
        if (key == nil || comment == nil || i >= [text length] ||
            [text characterAtIndex:i] != ')') {
          NSUInteger end = MIN([text length], NSMaxRange(found) + 40);
          [malformed
              addObject:[NSString
                            stringWithFormat:@"%@: %@", name,
                                             [text substringWithRange:NSMakeRange(
                                                                          found.location,
                                                                          end - found.location)]]];
        }
        else {
          [keys addObject:key];
        }
        found =
            [text rangeOfString:macro
                        options:0
                          range:NSMakeRange(NSMaxRange(found), [text length] - NSMaxRange(found))];
      }
    }
  }
  return keys;
}

static NSDictionary *Strings(NSString *dir, NSString *language)
{
  NSString *path = [NSString stringWithFormat:@"%@/%@.lproj/Localizable.strings", dir, language];
  NSString *text = [NSString stringWithContentsOfFile:path
                                             encoding:NSUTF8StringEncoding
                                                error:NULL];
  return text != nil ? [text propertyListFromStringsFileFormat] : nil;
}

/* The placeholders of a format in the order of their arguments, without
 * positions: "%@ %lu" and "%2$lu %1$@" both give (%@, %lu), so a
 * translation may swap two arguments.  "%%" is no placeholder. */
static NSArray *Placeholders(NSString *format)
{
  NSMutableDictionary *byPosition = [NSMutableDictionary dictionary];
  NSCharacterSet *ends =
      [NSCharacterSet characterSetWithCharactersInString:@"@dDiuUxXoOfeEgGcCsSp%"];
  NSUInteger i = 0, ordinal = 0;
  NSUInteger length = [format length];
  while (i < length) {
    NSUInteger start;
    NSString *spec;
    NSRange dollar;
    NSUInteger position;
    if ([format characterAtIndex:i] != '%') {
      i++;
      continue;
    }
    start = ++i;
    while (i < length && ![ends characterIsMember:[format characterAtIndex:i]]) {
      i++;
    }
    if (i >= length || [format characterAtIndex:i] == '%') {
      i++;
      continue;
    }
    spec = [format substringWithRange:NSMakeRange(start, i - start + 1)];
    dollar = [spec rangeOfString:@"$"];
    position = ++ordinal;
    if (dollar.location != NSNotFound) {
      position = (NSUInteger)[[spec substringToIndex:dollar.location] intValue];
      spec = [spec substringFromIndex:NSMaxRange(dollar)];
    }
    [byPosition setObject:spec forKey:[NSNumber numberWithUnsignedInteger:position]];
    i++;
  }
  return
      [byPosition objectsForKeys:[[byPosition allKeys] sortedArrayUsingSelector:@selector(compare:)]
                  notFoundMarker:@""];
}

static NSArray *Sorted(NSSet *set)
{
  return [[set allObjects] sortedArrayUsingSelector:@selector(compare:)];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSArray *parts = [NSArray arrayWithObjects:@"Workspace", @"Core", @"Platform", @"Extensions/Git",
                                             @"Extensions/Cloud", nil];
  NSUInteger p;

  START_SET("the strings files hold exactly the keys of the sources")
  for (p = 0; p < [parts count]; p++) {
    NSString *part = [parts objectAtIndex:p];
    NSString *dir = [@"../.." stringByAppendingPathComponent:part];
    NSMutableArray *malformed = [NSMutableArray array];
    NSSet *keys = KeysOfPart(dir, malformed);
    NSDictionary *english = Strings(dir, @"English");
    NSDictionary *german = Strings(dir, @"German");
    NSMutableSet *missing, *unused, *untranslated, *placeholders;
    NSString *raw;
    NSEnumerator *e;
    NSString *key;

    PASS([malformed count] == 0, "%s: every use names two literals (%s)", [part UTF8String],
         [[malformed description] UTF8String]);
    PASS(english != nil && german != nil, "%s has English and German strings", [part UTF8String]);

    missing = [NSMutableSet setWithSet:keys];
    [missing minusSet:[NSSet setWithArray:[english allKeys]]];
    PASS([missing count] == 0, "%s: no key is missing in English (%s)", [part UTF8String],
         [[Sorted(missing) description] UTF8String]);
    missing = [NSMutableSet setWithSet:keys];
    [missing minusSet:[NSSet setWithArray:[german allKeys]]];
    PASS([missing count] == 0, "%s: no key is missing in German (%s)", [part UTF8String],
         [[Sorted(missing) description] UTF8String]);

    unused = [NSMutableSet setWithArray:[english allKeys]];
    [unused addObjectsFromArray:[german allKeys]];
    [unused minusSet:keys];
    PASS([unused count] == 0, "%s: no key is unused (%s)", [part UTF8String],
         [[Sorted(unused) description] UTF8String]);

    /* make_strings flags a key it added; translating it removes the flag. */
    raw = [NSString stringWithContentsOfFile:
                        [dir stringByAppendingPathComponent:@"German.lproj/Localizable.strings"]
                                    encoding:NSUTF8StringEncoding
                                       error:NULL];
    PASS(raw != nil && [raw rangeOfString:@"Flag: untranslated"].location == NSNotFound,
         "%s: every German string is translated", [part UTF8String]);

    untranslated = [NSMutableSet set];
    placeholders = [NSMutableSet set];
    e = [keys objectEnumerator];
    while ((key = [e nextObject]) != nil) {
      NSString *value = [german objectForKey:key];
      if ([value length] == 0) {
        [untranslated addObject:key];
        continue;
      }
      if (![Placeholders(key) isEqual:Placeholders(value)] ||
          ![Placeholders(key) isEqual:Placeholders([english objectForKey:key] ?: key)]) {
        [placeholders addObject:key];
      }
    }
    PASS([untranslated count] == 0, "%s: no German string is empty (%s)", [part UTF8String],
         [[Sorted(untranslated) description] UTF8String]);
    PASS([placeholders count] == 0, "%s: translations keep the placeholders (%s)",
         [part UTF8String], [[Sorted(placeholders) description] UTF8String]);
  }
  END_SET("the strings files hold exactly the keys of the sources")

  [pool release];
  return 0;
}
