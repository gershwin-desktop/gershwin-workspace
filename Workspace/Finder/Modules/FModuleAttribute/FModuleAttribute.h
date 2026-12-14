/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * What the metadata search module stores, shared with the conversion of
 * search bar rows to smart folders and back.  The criteria hold the
 * MDKit name of the attribute under FModuleAttributeKey, the position of
 * the comparison pop-up under "how" and the text under "what".
 */

#ifndef FMODULE_ATTRIBUTE_H
#define FMODULE_ATTRIBUTE_H

#import <Foundation/Foundation.h>

static NSString *const FModuleAttributeKey = @"attribute";

/* MDKit's attribute types the module compares (attributes.plist). */
enum { FModuleAttributeText = 0, FModuleAttributeList = 1, FModuleAttributeNumber = 2 };

/* The comparisons offered for text and lists of text. */
enum { FModuleAttributeContains, FModuleAttributeIs, FModuleAttributeStarts, FModuleAttributeEnds };

/* The comparisons offered for numbers. */
enum { FModuleAttributeEqual, FModuleAttributeLess, FModuleAttributeGreater };

/* Whether the module offers the attribute, given its entry in MDKit's
 * attributes: one the index holds, of a type it compares, and not one
 * another module already searches for. */
static inline BOOL FModuleAttributeIsOffered(NSString *name, NSDictionary *info)
{
  static NSSet *others = nil;
  int type = [[info objectForKey:@"type"] intValue];

  if (others == nil) {
    others =
        [[NSSet alloc] initWithObjects:@"GSMDItemFSName", @"GSMDItemFSExtension", @"GSMDItemFSType",
                                       @"GSMDItemFSLabel", @"GSMDItemUserTags",
                                       @"GSMDItemFinderComment", @"GSMDItemTextContent", nil];
  }
  return info != nil && [[info objectForKey:@"searchable"] boolValue] &&
         [[info objectForKey:@"fsattribute"] boolValue] == NO &&
         (type == FModuleAttributeText || type == FModuleAttributeList ||
          type == FModuleAttributeNumber) &&
         [others containsObject:name] == NO;
}

#endif /* FMODULE_ATTRIBUTE_H */
