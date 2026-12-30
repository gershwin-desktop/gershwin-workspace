/* GWProgressPanel.m
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWProgressPanel.h"
#import "AppearanceMetrics.h"

/* The user's place for the window: its top left corner, which stays put
 * while the window grows and shrinks with its rows. */
static NSString *const GWProgressPanelTopLeftKey = @"GWProgressPanelTopLeft";

/* An operation over before this is not worth a window coming and going. */
static const NSTimeInterval GWProgressShowDelay = 0.5;

static NSFont *rowFont(void)
{
  return METRICS_FONT_SYSTEM_REGULAR_11;
}

/* A label of one line: the text field cell needs a little more than the
 * font's line height for its own inset. */
static CGFloat rowTextHeight(void)
{
  return ceil([rowFont() defaultLineHeightForFont]) + 2.0;
}

static CGFloat rowHeight(void)
{
  return METRICS_SPACE_12 + rowTextHeight() + METRICS_PROGRESS_LINE_GAP +
         NSProgressIndicatorPreferredThickness + METRICS_PROGRESS_LINE_GAP + rowTextHeight() +
         METRICS_SPACE_12;
}

static NSTextField *rowLabel(NSRect frame)
{
  NSTextField *field = [[NSTextField alloc] initWithFrame:frame];

  [field setEditable:NO];
  [field setSelectable:NO];
  [field setBezeled:NO];
  [field setBordered:NO];
  [field setDrawsBackground:NO];
  [field setFont:rowFont()];
  [[field cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
  [field setAutoresizingMask:NSViewWidthSizable];
  return field;
}

@implementation GWProgressRow

- (id)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self) {
    CGFloat textX = METRICS_CONTENT_SIDE_MARGIN + METRICS_PROGRESS_ICON_SIDE + METRICS_SPACE_12;
    CGFloat textW = NSWidth(frame) - textX - METRICS_CONTENT_SIDE_MARGIN;
    CGFloat textH = rowTextHeight();
    CGFloat barY = METRICS_SPACE_12 + textH + METRICS_PROGRESS_LINE_GAP;
    CGFloat barW = textW - METRICS_SPACE_8 - METRICS_PROGRESS_STOP_SIDE;
    CGFloat stopY =
        barY + (NSProgressIndicatorPreferredThickness - METRICS_PROGRESS_STOP_SIDE) / 2.0;

    [self setAutoresizingMask:NSViewWidthSizable];

    _iconView = [[NSImageView alloc]
        initWithFrame:NSMakeRect(METRICS_CONTENT_SIDE_MARGIN,
                                 floor((NSHeight(frame) - METRICS_PROGRESS_ICON_SIDE) / 2.0),
                                 METRICS_PROGRESS_ICON_SIDE, METRICS_PROGRESS_ICON_SIDE)];
    [_iconView setImageScaling:NSImageScaleProportionallyUpOrDown];
    [_iconView setEditable:NO];
    [self addSubview:_iconView];
    RELEASE(_iconView);

    _titleField = rowLabel(NSMakeRect(textX, METRICS_SPACE_12, textW, textH));
    [self addSubview:_titleField];
    RELEASE(_titleField);

    _bar = [[NSProgressIndicator alloc]
        initWithFrame:NSMakeRect(textX, barY, barW, NSProgressIndicatorPreferredThickness)];
    [_bar setStyle:NSProgressIndicatorBarStyle];
    [_bar setMinValue:0.0];
    [_bar setIndeterminate:YES];
    [_bar setAutoresizingMask:NSViewWidthSizable];
    [self addSubview:_bar];
    RELEASE(_bar);

    _stopButton = [[NSButton alloc]
        initWithFrame:NSMakeRect(textX + barW + METRICS_SPACE_8, stopY, METRICS_PROGRESS_STOP_SIDE,
                                 METRICS_PROGRESS_STOP_SIDE)];
    [_stopButton setButtonType:NSMomentaryChangeButton];
    [_stopButton setBordered:NO];
    [_stopButton setImagePosition:NSImageOnly];
    [_stopButton setImage:[NSImage imageNamed:@"GSStop"]];
    [_stopButton setToolTip:NSLocalizedString(@"Stop", @"")];
    [_stopButton setTarget:self];
    [_stopButton setAction:@selector(stop:)];
    [_stopButton setAutoresizingMask:NSViewMinXMargin];
    [self addSubview:_stopButton];
    RELEASE(_stopButton);

    _statusField = rowLabel(
        NSMakeRect(textX, barY + NSProgressIndicatorPreferredThickness + METRICS_PROGRESS_LINE_GAP,
                   textW, textH));
    [_statusField setTextColor:[NSColor disabledControlTextColor]];
    [self addSubview:_statusField];
    RELEASE(_statusField);
  }
  return self;
}

- (BOOL)isFlipped
{
  return YES;
}

- (id<GWProgressRowDelegate>)delegate
{
  return _delegate;
}

- (void)setDelegate:(id<GWProgressRowDelegate>)delegate
{
  _delegate = delegate;
}

- (void)setIcon:(NSImage *)icon
{
  [_iconView setImage:icon];
}

- (void)setTitle:(NSString *)title
{
  [_titleField setStringValue:(title != nil) ? title : @""];
}

- (NSString *)title
{
  return [_titleField stringValue];
}

- (void)setStatus:(NSString *)status
{
  [_statusField setStringValue:(status != nil) ? status : @""];
}

- (NSString *)status
{
  return [_statusField stringValue];
}

- (void)setIndeterminate:(BOOL)flag
{
  if (flag == [_bar isIndeterminate]) {
    return;
  }
  [_bar setIndeterminate:flag];
  if (flag && [self window] != nil) {
    [_bar startAnimation:nil];
  }
  else {
    [_bar stopAnimation:nil];
  }
}

- (void)setMaxValue:(double)value
{
  [self setIndeterminate:NO];
  [_bar setMaxValue:(value > 0.0) ? value : 1.0];
  [_bar setDoubleValue:0.0];
}

- (void)setDoubleValue:(double)value
{
  [_bar setDoubleValue:value];
}

- (double)doubleValue
{
  return [_bar doubleValue];
}

- (void)setStopEnabled:(BOOL)flag
{
  [_stopButton setEnabled:flag];
}

- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  /* An indeterminate bar animates only while it can be seen. */
  if ([_bar isIndeterminate]) {
    if ([self window] != nil) {
      [_bar startAnimation:nil];
    }
    else {
      [_bar stopAnimation:nil];
    }
  }
}

- (void)stop:(id)sender
{
  [_delegate progressRowDidRequestStop:self];
}

@end

/* The rows one above the other, with a line between two of them. */
@interface GWProgressListView : NSView
@end

@implementation GWProgressListView

- (BOOL)isFlipped
{
  return YES;
}

- (void)drawRect:(NSRect)rect
{
  NSArray *rows = [self subviews];
  NSUInteger i;

  [[NSColor controlBackgroundColor] set];
  NSRectFill(rect);
  [[NSColor gridColor] set];
  for (i = 1; i < [rows count]; i++) {
    NSRect line = [[rows objectAtIndex:i] frame];

    line.size.height = 1.0;
    NSRectFill(NSIntersectionRect(line, rect));
  }
}

@end

/* The window of the rows, which knows when it is being drawn.  Drawing a bar
 * can serve the calls that wait for this thread: the theme tells the Dock how
 * far the bar got, and a message being sent runs the loop. */
@interface GWProgressWindow : NSPanel {
  NSUInteger _drawings;
  id _listener;
  SEL _action;
}

- (BOOL)isDrawing;

/* Sends action to listener from the run loop, once, when the drawing going
 * on is over. */
- (void)whenDrawnPerform:(SEL)action target:(id)listener;

@end

@implementation GWProgressWindow

- (BOOL)isDrawing
{
  return _drawings > 0;
}

- (void)whenDrawnPerform:(SEL)action target:(id)listener
{
  _action = action;
  _listener = listener;
}

- (void)drawingDidEnd
{
  id listener = _listener;

  _drawings--;
  if (_drawings > 0 || listener == nil) {
    return;
  }
  _listener = nil;
  [listener performSelector:_action
                 withObject:nil
                 afterDelay:0.0
                    inModes:[NSArray arrayWithObjects:NSDefaultRunLoopMode, NSModalPanelRunLoopMode,
                                                      NSEventTrackingRunLoopMode, nil]];
}

/* Coming to the screen, the window draws its views without -display. */
- (void)orderWindow:(NSWindowOrderingMode)place relativeTo:(NSInteger)otherWindow
{
  _drawings++;
  @try {
    [super orderWindow:place relativeTo:otherWindow];
  }
  @finally {
    [self drawingDidEnd];
  }
}

- (void)display
{
  _drawings++;
  @try {
    [super display];
  }
  @finally {
    [self drawingDidEnd];
  }
}

- (void)displayIfNeeded
{
  _drawings++;
  @try {
    [super displayIfNeeded];
  }
  @finally {
    [self drawingDidEnd];
  }
}

@end

@implementation GWProgressPanel

+ (GWProgressPanel *)sharedPanel
{
  static GWProgressPanel *shared = nil;

  if (shared == nil) {
    shared = [GWProgressPanel new];
  }
  return shared;
}

- (id)init
{
  self = [super init];
  if (self) {
    NSRect contentRect = NSMakeRect(0, 0, METRICS_PROGRESS_WIN_WIDTH, rowHeight());

    _rows = [NSMutableArray new];
    /* Not deferred: the frame changes as rows come and go, also before
     * the panel is first shown, and a window that does not exist yet on
     * the screen is placed by the window manager on its own terms. */
    _panel = [[GWProgressWindow alloc]
        initWithContentRect:contentRect
                  styleMask:(NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask)
                    backing:NSBackingStoreBuffered
                      defer:NO];
    [_panel setTitle:NSLocalizedString(@"Progress", @"")];
    [_panel setReleasedWhenClosed:NO];
    [_panel setHidesOnDeactivate:NO];
    [_panel setFloatingPanel:NO];
    [_panel setBecomesKeyOnlyIfNeeded:YES];

    _scrollView = [[NSScrollView alloc] initWithFrame:contentRect];
    /* The scroller comes with the fifth row (layoutRows): an autohidden one
     * still takes its width from the rows. */
    [_scrollView setHasVerticalScroller:NO];
    [_scrollView setBorderType:NSNoBorder];
    [_scrollView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    _listView = [[GWProgressListView alloc] initWithFrame:contentRect];
    [_listView setAutoresizingMask:NSViewWidthSizable];
    [_scrollView setDocumentView:_listView];
    RELEASE(_listView);

    [_panel setContentView:_scrollView];
    RELEASE(_scrollView);

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(panelDidMove:)
                                                 name:NSWindowDidMoveNotification
                                               object:_panel];
  }
  return self;
}

- (void)dealloc
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self];
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  RELEASE(_rows);
  RELEASE(_panel);
  [super dealloc];
}

- (NSArray *)rows
{
  return _rows;
}

- (NSPanel *)panel
{
  return _panel;
}

/* The rows stacked from the top; the window as tall as its rows, up to a
 * limit, with its top edge where the user left it. */
- (void)layoutRows
{
  CGFloat height = rowHeight();
  CGFloat width;
  NSUInteger visible = MIN([_rows count], METRICS_PROGRESS_MAX_VISIBLE_ROWS);
  NSRect frame = [_panel frame];
  NSRect content;
  NSUInteger i;

  [_scrollView setHasVerticalScroller:([_rows count] > METRICS_PROGRESS_MAX_VISIBLE_ROWS)];
  width = NSWidth([[_scrollView contentView] frame]);

  for (i = 0; i < [_rows count]; i++) {
    [[_rows objectAtIndex:i] setFrame:NSMakeRect(0, (CGFloat)i * height, width, height)];
  }
  [_listView setFrame:NSMakeRect(0, 0, width, (CGFloat)[_rows count] * height)];
  [_listView setNeedsDisplay:YES];

  if (visible == 0) {
    return;
  }
  content = [_panel contentRectForFrameRect:frame];
  content.origin.y = NSMaxY(content) - ((CGFloat)visible * height);
  content.size.height = (CGFloat)visible * height;
  [_panel setFrame:[_panel frameRectForContentRect:content] display:YES];
}

/* Puts the rows there are into the window and takes the others out.  An
 * operation can begin or end while the window is being drawn; a view that
 * leaves the window in its own drawing makes that drawing fail, and the loop
 * then never draws a window again.  So the views follow once it is drawn. */
- (void)updateList
{
  GWProgressWindow *window = (GWProgressWindow *)_panel;
  NSArray *shown;
  NSUInteger i;

  if ([window isDrawing]) {
    [window whenDrawnPerform:@selector(updateList) target:self];
    return;
  }
  shown = [NSArray arrayWithArray:[_listView subviews]];
  for (i = 0; i < [shown count]; i++) {
    GWProgressRow *row = [shown objectAtIndex:i];

    if ([_rows indexOfObjectIdenticalTo:row] == NSNotFound) {
      [row removeFromSuperview];
    }
  }
  for (i = 0; i < [_rows count]; i++) {
    GWProgressRow *row = [_rows objectAtIndex:i];

    if ([row superview] != _listView) {
      [_listView addSubview:row];
    }
  }
  if ([_rows count] == 0) {
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(showPanel)
                                               object:nil];
    [_panel orderOut:nil];
    return;
  }
  [self layoutRows];
}

- (GWProgressRow *)addRowWithDelegate:(id<GWProgressRowDelegate>)delegate
{
  CGFloat width = NSWidth([[_scrollView contentView] frame]);
  GWProgressRow *row = [[GWProgressRow alloc] initWithFrame:NSMakeRect(0, 0, width, rowHeight())];

  [row setDelegate:delegate];
  [_rows addObject:row];
  RELEASE(row);
  [self updateList];

  if ([_panel isVisible] == NO) {
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(showPanel)
                                               object:nil];
    [self performSelector:@selector(showPanel) withObject:nil afterDelay:GWProgressShowDelay];
  }
  return row;
}

+ (NSPoint)topLeftForSavedPoint:(NSString *)saved size:(NSSize)size screenFrame:(NSRect)screen
{
  NSPoint place;

  if (saved != nil) {
    place = NSPointFromString(saved);
    /* A place on a screen that is gone, or one that would put part of the
     * window off this one, is as good as missing. */
    if (NSContainsRect(screen,
                       NSMakeRect(place.x, place.y - size.height, size.width, size.height))) {
      return place;
    }
  }
  return NSMakePoint(NSMinX(screen) + floor((NSWidth(screen) - size.width) / 2.0),
                     NSMaxY(screen) - METRICS_PANEL_SCREEN_TOP_GAP);
}

/* Only a move of the window on the screen is the user's: before it is
 * shown, the window is only being laid out. */
- (void)panelDidMove:(NSNotification *)notification
{
  NSRect frame = [_panel frame];

  if ([_panel isVisible] == NO) {
    return;
  }
  [[NSUserDefaults standardUserDefaults]
      setObject:NSStringFromPoint(NSMakePoint(NSMinX(frame), NSMaxY(frame)))
         forKey:GWProgressPanelTopLeftKey];
}

/* Near the top of the screen like Go To and Run, or where the user last
 * put it. */
- (void)showPanel
{
  NSScreen *screen = ([_panel screen] != nil) ? [_panel screen] : [NSScreen mainScreen];

  if ([_rows count] == 0 || [_panel isVisible]) {
    return;
  }
  [_panel setFrameTopLeftPoint:[GWProgressPanel
                                   topLeftForSavedPoint:[[NSUserDefaults standardUserDefaults]
                                                            stringForKey:GWProgressPanelTopLeftKey]
                                                   size:[_panel frame].size
                                            screenFrame:[screen frame]]];
  [_panel orderFront:nil];
  /* The rows changed while the panel was off the screen, where nothing
   * was drawn. */
  [_panel display];
}

- (void)removeRow:(GWProgressRow *)row
{
  if ([_rows indexOfObjectIdenticalTo:row] == NSNotFound) {
    return;
  }
  [row setDelegate:nil];
  [_rows removeObjectIdenticalTo:row];
  [self updateList];
}

@end
