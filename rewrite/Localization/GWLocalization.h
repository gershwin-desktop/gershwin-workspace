/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The one way the rewrite's code names a string the user reads
 * (Documentation/rewrite/specs/Shell.md, S-SHELL-400).
 *
 * Each string is looked up by its English text in Localizable.strings of
 * the bundle the code is built into: the application, GWCore, GWPlatform
 * or an extension.  A framework or extension names one of its own classes
 * in GW_LOCALIZATION_CLASS (from its GNUmakefile), since the main bundle
 * is the application's; without it, as for the application and for the
 * unit tests that build a source on its own, the main bundle is used.  The
 * language is the first of the user's NSLanguages that the bundle has, as
 * everywhere in GNUstep.
 *
 * The key and the comment are each a string literal (adjacent literals
 * join, as clang-format splits long ones), so that update-strings.sh and
 * the tests find every key in the sources. */

#ifndef GW_LOCALIZATION_H
#define GW_LOCALIZATION_H

#import <Foundation/Foundation.h>

#define GW_LOCALIZATION_QUOTE2(x) #x
#define GW_LOCALIZATION_QUOTE(x) GW_LOCALIZATION_QUOTE2(x)

static inline NSBundle *GWLocalizationBundle(void)
{
  static NSBundle *bundle;
  if (bundle == nil) {
#ifdef GW_LOCALIZATION_CLASS
    bundle =
        [NSBundle bundleForClass:NSClassFromString(@GW_LOCALIZATION_QUOTE(GW_LOCALIZATION_CLASS))];
#else
    bundle = [NSBundle mainBundle];
#endif
  }
  return bundle;
}

/* The translation of key, a literal; key itself where there is none. */
#define GWLocalized(key, comment)                                                                  \
  NSLocalizedStringFromTableInBundle((key), nil, GWLocalizationBundle(), (comment))

/* Marks a literal of a table as a key of the strings file; the table's
 * user translates it later with GWLocalizedKey. */
#define GWLocalizedNoop(key, comment) (key)

/* The translation of a key held in a variable, which GWLocalizedNoop has
 * marked where it is written. */
static inline NSString *GWLocalizedKey(NSString *key)
{
  if (key == nil) {
    return nil;
  }
  return [GWLocalizationBundle() localizedStringForKey:key value:key table:nil];
}

#endif
