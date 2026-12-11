/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The kinds of file the kind module tells apart.  Header only: the module
 * bundle is loaded into Workspace and into the search tool, and a function
 * compiled into both would be defined twice in Workspace. */

#ifndef GW_SEARCH_KINDS_H
#define GW_SEARCH_KINDS_H

#import <Foundation/Foundation.h>
#include <string.h>

/* The kind module's "what": the position of the kind in its pop-up. */
typedef enum {
  GWSearchKindPlain = 0,
  GWSearchKindFolder,
  GWSearchKindTool,
  GWSearchKindLink,
  GWSearchKindApplication,
  GWSearchKindImage,
  GWSearchKindMovie,
  GWSearchKindMusic,
  GWSearchKindDocument
} GWSearchKind;

/* The kind of a file name extension, compared without case;
 * GWSearchKindPlain for an extension of no group.  Lists are lower case,
 * space separated, with spaces around, so a whole word is matched. */
static inline GWSearchKind GWSearchKindForExtension(NSString *extension)
{
  static const struct {
    GWSearchKind kind;
    const char *extensions;
  } groups[] = {
    { GWSearchKindImage, " png jpg jpeg jpe gif tif tiff bmp ico icns svg webp xpm xbm tga psd "
                         "heic heif avif raw cr2 nef dng xcf " },
    { GWSearchKindMovie, " mov mp4 m4v avi mkv mpg mpeg webm ogv wmv flv 3gp mts " },
    { GWSearchKindMusic, " mp3 m4a aac wav aif aiff aifc flac ogg oga opus wma mid midi " },
    { GWSearchKindDocument, " pdf txt text rtf rtfd md doc docx odt ott ods ots odp otp odg xls "
                            "xlsx ppt pptx pages numbers key csv tex epub ps djvu html htm " },
  };
  const char *word;
  NSUInteger i;

  if ([extension length] == 0 || [extension rangeOfString:@" "].location != NSNotFound) {
    return GWSearchKindPlain;
  }
  word = [[NSString stringWithFormat:@" %@ ", [extension lowercaseString]] UTF8String];
  for (i = 0; i < sizeof(groups) / sizeof(groups[0]); i++) {
    if (strstr(groups[i].extensions, word) != NULL) {
      return groups[i].kind;
    }
  }
  return GWSearchKindPlain;
}

#endif
