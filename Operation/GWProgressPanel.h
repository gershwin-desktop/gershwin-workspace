/* GWProgressPanel.h
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class GWProgressRow;

@protocol GWProgressRowDelegate <NSObject>
/* The stop button was pressed; the operation decides what stopping means
 * and removes its row when it is over. */
- (void)progressRowDidRequestStop:(GWProgressRow *)row;
@end

/* One long-running operation in the progress window: what it is, how far
 * it got, and a button to stop it. */
@interface GWProgressRow : NSView {
  NSImageView *_iconView;
  NSTextField *_titleField;
  NSProgressIndicator *_bar;
  NSButton *_stopButton;
  NSTextField *_statusField;
  id<GWProgressRowDelegate> _delegate;
}

- (id<GWProgressRowDelegate>)delegate;

- (void)setDelegate:(id<GWProgressRowDelegate>)delegate;

- (void)setIcon:(NSImage *)icon;

/* "Copying 12 of 340 items to “Documents”". */
- (void)setTitle:(NSString *)title;

- (NSString *)title;

/* "1.2 GB of 4.5 GB - About 30 seconds". */
- (void)setStatus:(NSString *)status;

- (NSString *)status;

/* For as long as there is no telling how much is left. */
- (void)setIndeterminate:(BOOL)flag;

- (void)setMaxValue:(double)value;

- (void)setDoubleValue:(double)value;

- (double)doubleValue;

/* Off once stopping has begun: a second press would only queue a second
 * stop behind the first. */
- (void)setStopEnabled:(BOOL)flag;

@end

/* The one window every long-running operation of the workspace reports
 * its progress in. */
@interface GWProgressPanel : NSObject {
  NSPanel *_panel;
  NSScrollView *_scrollView;
  NSView *_listView;
  NSMutableArray *_rows;
}

+ (GWProgressPanel *)sharedPanel;

/* The row is shown at once in the list (while the window is being drawn, once
 * that is over); the window itself comes up only when the operation outlasts
 * a moment, so quick ones do not flash it. */
- (GWProgressRow *)addRowWithDelegate:(id<GWProgressRowDelegate>)delegate;

/* The window goes with its last row; a row removed while the window is being
 * drawn leaves it once that is over. */
- (void)removeRow:(GWProgressRow *)row;

- (NSArray *)rows;

/* Where the window's top left corner goes: the place the user last moved
 * it to (an NSStringFromPoint string, nil if none) while it keeps the
 * window on the screen, else centered across near the top. */
+ (NSPoint)topLeftForSavedPoint:(NSString *)saved size:(NSSize)size screenFrame:(NSRect)screen;

- (NSPanel *)panel;

@end
