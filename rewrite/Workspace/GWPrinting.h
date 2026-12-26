/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* File > Print (S-OPS-908): each chosen file goes through the toolkit's
 * print operation, so the standard Print panel (printer, copies, pages,
 * PDF, Preview) asks first and the toolkit's printing system delivers the
 * job, telling itself what it cannot deliver.  Text and pictures print; a
 * file that cannot be read or printed is told with an alert. */

#import <AppKit/AppKit.h>

typedef NS_ENUM(NSInteger, GWPrintContent) {
  GWPrintContentNone,
  GWPrintContentText,
  GWPrintContentRichText,
  GWPrintContentPicture
};

/* What the file at path prints as, from its name and its first bytes. */
GWPrintContent GWPrintContentOf(NSString *path, NSData *head);

/* A view showing data, the content of path, laid out for the printable
 * area of printInfo's pages; nil when it cannot be printed. */
NSView *GWPrintViewFor(NSString *path, NSData *data, NSPrintInfo *printInfo);

@interface GWPrintJob : NSObject
/* Reads paths off the main thread, then prints them one after the other,
 * each with the Print panel, as a sheet of window when there is one.
 * Cancel in the panel ends the job. */
+ (void)printFiles:(NSArray *)paths window:(NSWindow *)window;
@end
