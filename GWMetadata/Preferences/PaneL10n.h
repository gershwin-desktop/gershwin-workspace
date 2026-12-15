/* PaneL10n.h: text from a preference pane's own Localizable.strings.
 *
 * A pane is loaded into System Preferences, so NSLocalizedString would look
 * in the application's tables; PPLocalizedString looks in the bundle the
 * calling class was loaded from. The key is returned when it has no entry.
 */
#import <Foundation/Foundation.h>

#ifndef PPLocalizedString
#define PPLocalizedString(key) \
  [[NSBundle bundleForClass: [self class]] localizedStringForKey: (key) value: @"" table: nil]

/* The same, in a C function: CLASS is any class of the pane. */
#define PPLocalizedStringForClass(key, CLASS) \
  [[NSBundle bundleForClass: (CLASS)] localizedStringForKey: (key) value: @"" table: nil]
#endif
