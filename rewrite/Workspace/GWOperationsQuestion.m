/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWOperationsQuestion.h"
#import "GWLocalization.h"
#import "GWPanelMetrics.h"
#import "GWQuestionRules.h"

static const CGFloat IconSide = 48;
static const CGFloat MinimumWidth = 500;

/* The modes a panel may be started in: a question can arrive while another
 * application panel or a test protocol request runs the loop. */
static NSArray *QuestionModes(void)
{
  return @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ];
}

@interface GWQuestion : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSArray *buttons;
@property (nonatomic) NSInteger cancelIndex;
@property (nonatomic, copy) NSArray *checkboxes;
@property (nonatomic, copy) NSArray *states;
@property (nonatomic, copy) void (^reply)(NSUInteger index, NSArray *checked);
/* Shown beside the text; the application's icon when nil. */
@property (nonatomic, strong) NSImage *picture;
/* A confirmation before the work starts opens under the menu bar, like the small dialogs; a
 * question during the work opens in the middle of the screen. */
@property (nonatomic) BOOL atTop;
@end

@implementation GWQuestion
@end

/* The panel's buttons end its session with their index. */
@interface GWQuestionTarget : NSObject
- (void)answer:(id)sender;
@end

@implementation GWQuestionTarget
- (void)answer:(id)sender
{
  [NSApp stopModalWithCode:[sender tag]];
}
@end

/* A notice's panel: pressed with the pointer, never key, so the window the
 * user types in keeps the keyboard (S-DESK-049). */
@interface GWNoticePanel : NSPanel
@end

@implementation GWNoticePanel
- (BOOL)canBecomeKeyWindow
{
  return NO;
}
@end

/* Closes a notice, which no modal session waits for. */
@interface GWNoticeTarget : NSObject
@property (nonatomic, strong) NSPanel *panel;
- (void)answer:(id)sender;
@end

/* The notices on screen, kept until their OK is pressed. */
static NSMutableSet *Notices;

@implementation GWNoticeTarget
- (void)answer:(id)sender
{
  [_panel orderOut:nil];
  [Notices removeObject:self];
}
@end

static NSMutableArray *Pending;
static BOOL Showing;

@implementation GWOperationsQuestion

+ (BOOL)isAsking
{
  return Showing || [Pending count] > 0;
}

+ (void)askTitle:(NSString *)title
            text:(NSString *)text
         buttons:(NSArray *)buttons
     cancelIndex:(NSInteger)cancelIndex
      checkboxes:(NSArray *)checkboxes
          states:(NSArray *)states
           reply:(void (^)(NSUInteger index, NSArray *checked))reply
{
  [self askTitle:title
             text:text
          buttons:buttons
      cancelIndex:cancelIndex
       checkboxes:checkboxes
           states:states
            atTop:NO
            reply:reply];
}

+ (void)askTitle:(NSString *)title
            text:(NSString *)text
         buttons:(NSArray *)buttons
     cancelIndex:(NSInteger)cancelIndex
      checkboxes:(NSArray *)checkboxes
          states:(NSArray *)states
           atTop:(BOOL)atTop
           reply:(void (^)(NSUInteger index, NSArray *checked))reply
{
  GWQuestion *question = [[GWQuestion alloc] init];
  question.atTop = atTop;
  question.title = title;
  question.text = text;
  question.buttons = [buttons count] > 0 ? buttons : @[ GWLocalized(@"OK", @"button") ];
  question.cancelIndex = cancelIndex;
  question.checkboxes = checkboxes;
  question.states = states;
  question.reply = reply;
  if (Pending == nil) {
    Pending = [NSMutableArray array];
  }
  [Pending addObject:question];
  [self scheduleNext];
}

+ (void)askTitle:(NSString *)title
            text:(NSString *)text
         buttons:(NSArray *)buttons
     cancelIndex:(NSInteger)cancelIndex
           reply:(void (^)(NSUInteger index))reply
{
  [self askTitle:title text:text buttons:buttons cancelIndex:cancelIndex atTop:NO reply:reply];
}

+ (void)confirmTitle:(NSString *)title
                text:(NSString *)text
             buttons:(NSArray *)buttons
         cancelIndex:(NSInteger)cancelIndex
               reply:(void (^)(NSUInteger index))reply
{
  [self askTitle:title text:text buttons:buttons cancelIndex:cancelIndex atTop:YES reply:reply];
}

+ (void)askTitle:(NSString *)title
            text:(NSString *)text
         buttons:(NSArray *)buttons
     cancelIndex:(NSInteger)cancelIndex
           atTop:(BOOL)atTop
           reply:(void (^)(NSUInteger index))reply
{
  void (^done)(NSUInteger) = [reply copy];
  [self askTitle:title
             text:text
          buttons:buttons
      cancelIndex:cancelIndex
       checkboxes:nil
           states:nil
            atTop:atTop
            reply:^(NSUInteger index, NSArray *checked) {
              if (done != nil) {
                done(index);
              }
            }];
}

+ (void)tellTitle:(NSString *)title text:(NSString *)text
{
  [self askTitle:title
             text:text
          buttons:@[ GWLocalized(@"OK", @"button") ]
      cancelIndex:0
            reply:nil];
}

+ (void)noteTitle:(NSString *)title text:(NSString *)text
{
  GWQuestion *notice = [[GWQuestion alloc] init];
  notice.title = title;
  notice.text = text;
  notice.buttons = @[ GWLocalized(@"OK", @"button") ];
  notice.cancelIndex = 0;
  /* A notice warns; the system's caution sign says so. */
  notice.picture = [NSImage imageNamed:@"NSCaution"];
  GWNoticeTarget *target = [[GWNoticeTarget alloc] init];
  target.panel = [self panelOfClass:[GWNoticePanel class]
                                for:notice
                             target:target
                         checkboxes:[NSMutableArray array]];
  if (Notices == nil) {
    Notices = [NSMutableSet set];
  }
  [Notices addObject:target];
  [target.panel center];
  /* Above the windows opened after it, as an alert is. */
  [target.panel setLevel:NSModalPanelWindowLevel];
  [target.panel orderFront:nil];
}

+ (void)scheduleNext
{
  if (Showing || [Pending count] == 0) {
    return;
  }
  [[NSRunLoop mainRunLoop] performSelector:@selector(showNext:)
                                    target:self
                                  argument:nil
                                     order:0
                                     modes:QuestionModes()];
}

static CGFloat TextHeight(NSString *text, NSFont *font, CGFloat width)
{
  if ([text length] == 0) {
    return 0;
  }
  NSRect r = [text boundingRectWithSize:NSMakeSize(width, 1e6)
                                options:NSStringDrawingUsesLineFragmentOrigin
                             attributes:@{ NSFontAttributeName : font }];
  return ceil(NSHeight(r)) + 4;
}

static NSTextField *Label(NSString *text, NSFont *font, NSRect frame)
{
  NSTextField *field = [[NSTextField alloc] initWithFrame:frame];
  [field setStringValue:text ?: @""];
  [field setFont:font];
  [field setEditable:NO];
  [field setSelectable:NO];
  [field setBezeled:NO];
  [field setBordered:NO];
  [field setDrawsBackground:NO];
  [[field cell] setWraps:YES];
  return field;
}

+ (NSPanel *)panelFor:(GWQuestion *)question
               target:(id)target
           checkboxes:(NSMutableArray *)boxes
{
  return [self panelOfClass:[NSPanel class] for:question target:target checkboxes:boxes];
}

+ (NSPanel *)panelOfClass:(Class)panelClass
                      for:(GWQuestion *)question
                   target:(id)target
               checkboxes:(NSMutableArray *)boxes
{
  NSFont *titleFont = [NSFont boldSystemFontOfSize:13];
  NSFont *textFont = [NSFont systemFontOfSize:11];
  NSFont *buttonFont = [NSFont systemFontOfSize:12];

  /* Buttons are as wide as their titles so translations never clip. */
  NSMutableArray *widths = [NSMutableArray array];
  CGFloat buttonsWidth = 0;
  for (NSString *title in question.buttons) {
    CGFloat w = ceil([title sizeWithAttributes:@{ NSFontAttributeName : buttonFont }].width) + 28;
    w = MAX(w, GWPanelMinimumButtonWidth);
    [widths addObject:@(w)];
    buttonsWidth += w + GWPanelGap;
  }
  CGFloat width = MAX(MinimumWidth, buttonsWidth - GWPanelGap + 2 * GWPanelMargin);
  CGFloat textLeft = GWPanelMargin + IconSide + 16;
  CGFloat textWidth = width - textLeft - GWPanelMargin;
  CGFloat titleHeight = TextHeight(question.title, titleFont, textWidth);
  CGFloat textHeight = TextHeight(question.text, textFont, textWidth);
  CGFloat checkHeight = 22 * (CGFloat)[question.checkboxes count];
  CGFloat textBlock = titleHeight + (textHeight > 0 ? 8 + textHeight : 0) +
                      (checkHeight > 0 ? 10 + checkHeight : 0);
  CGFloat height =
      GWPanelMargin + MAX(IconSide, textBlock) + 20 + GWPanelButtonHeight + GWPanelMargin;

  NSPanel *panel = [[panelClass alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
                                              styleMask:NSTitledWindowMask
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
  [panel setTitle:@""];
  [panel setReleasedWhenClosed:NO];
  NSView *content = [panel contentView];

  NSImageView *icon = [[NSImageView alloc]
      initWithFrame:NSMakeRect(GWPanelMargin, height - GWPanelMargin - IconSide, IconSide,
                               IconSide)];
  [icon setImage:question.picture ?: [NSApp applicationIconImage]];
  /* A smaller picture is brought up to the slot, as the application's is. */
  [icon setImageScaling:NSImageScaleProportionallyUpOrDown];
  [icon setEditable:NO];
  [content addSubview:icon];

  CGFloat y = height - GWPanelMargin;
  [content addSubview:Label(question.title, titleFont,
                            NSMakeRect(textLeft, y - titleHeight, textWidth, titleHeight))];
  y -= titleHeight;
  if (textHeight > 0) {
    y -= 8;
    [content addSubview:Label(question.text, textFont,
                              NSMakeRect(textLeft, y - textHeight, textWidth, textHeight))];
    y -= textHeight;
  }
  if (checkHeight > 0) {
    y -= 10;
  }
  for (NSUInteger i = 0; i < [question.checkboxes count]; i++) {
    y -= 22;
    NSButton *box = [[NSButton alloc] initWithFrame:NSMakeRect(textLeft, y, textWidth, 22)];
    [box setButtonType:NSSwitchButton];
    [box setTitle:[question.checkboxes objectAtIndex:i]];
    [box setFont:textFont];
    BOOL on = i < [question.states count] && [[question.states objectAtIndex:i] boolValue];
    [box setState:on ? NSOnState : NSOffState];
    [content addSubview:box];
    [boxes addObject:box];
  }

  /* The default sits at the right edge and the others follow it leftwards
   * in the order given, so a destructive choice listed later never sits
   * beside the default (S-OPS-101). */
  CGFloat x = width - GWPanelMargin;
  NSInteger cancel =
      question.cancelIndex >= 0 ? question.cancelIndex : (NSInteger)[question.buttons count] - 1;
  for (NSUInteger i = 0; i < [question.buttons count]; i++) {
    CGFloat w = [[widths objectAtIndex:i] doubleValue];
    x -= w;
    NSButton *button =
        [[NSButton alloc] initWithFrame:NSMakeRect(x, GWPanelMargin, w, GWPanelButtonHeight)];
    [button setTitle:[question.buttons objectAtIndex:i]];
    [button setFont:buttonFont];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setTag:(NSInteger)i];
    [button setTarget:target];
    [button setAction:@selector(answer:)];
    if (i == 0) {
      [button setKeyEquivalent:@"\r"];
    }
    else if ((NSInteger)i == cancel) {
      [button setKeyEquivalent:@"\e"];
    }
    [content addSubview:button];
    x -= GWPanelGap;
  }
  return panel;
}

/* The toolkit's alert panel, the one Help > Workspace Help shows, so every
 * question and alert of the application looks and answers the same way:
 * the theme sizes and places it, and Return presses the default. */
+ (NSUInteger)runAlertFor:(GWQuestion *)question
{
  NSAlert *alert = [[NSAlert alloc] init];
  [alert setMessageText:question.title ?: @""];
  [alert setInformativeText:question.text ?: @""];
  /* The application's icon, as on the alert panel of Workspace Help; the
   * alert would otherwise wear the caution sign. */
  [alert setIcon:question.picture ?: [NSApp applicationIconImage]];
  NSUInteger count = [question.buttons count];
  NSUInteger cancel = GWQuestionCancelIndex(count, question.cancelIndex);
  for (NSUInteger i = 0; i < count; i++) {
    NSButton *button = [alert addButtonWithTitle:[question.buttons objectAtIndex:i]];
    /* Escape presses the cancel choice whatever it is called; the alert
     * itself gives it only to a button titled Cancel. */
    if (i == cancel && i > 0) {
      [button setKeyEquivalent:@"\e"];
      [button setKeyEquivalentModifierMask:0];
    }
  }
  return GWQuestionIndexForAlertReturn([alert runModal], count, question.cancelIndex);
}

+ (void)showNext:(id)unused
{
  if (Showing || [Pending count] == 0) {
    return;
  }
  GWQuestion *question = [Pending firstObject];
  [Pending removeObjectAtIndex:0];
  Showing = YES;
  if (GWQuestionFitsAlert([question.buttons count], [question.checkboxes count])) {
    NSUInteger index = [self runAlertFor:question];
    Showing = NO;
    if (question.reply != nil) {
      question.reply(index, @[]);
    }
    [self scheduleNext];
    return;
  }
  GWQuestionTarget *target = [[GWQuestionTarget alloc] init];
  NSMutableArray *boxes = [NSMutableArray array];
  NSPanel *panel = [self panelFor:question target:target checkboxes:boxes];
  if (question.atTop) {
    GWPlacePanelBelowMenuBar(panel);
    /* Shown before the modal session, which would centre a panel that is not on screen. */
    [panel orderFront:nil];
  }
  else {
    [panel center];
  }
  NSInteger answer = [NSApp runModalForWindow:panel];
  NSMutableArray *checked = [NSMutableArray array];
  for (NSButton *box in boxes) {
    [checked addObject:@([box state] == NSOnState)];
  }
  [panel orderOut:nil];
  Showing = NO;
  if (answer < 0 || answer >= (NSInteger)[question.buttons count]) {
    /* A session ended by anything but a button counts as the cancel
     * choice, never as the default. */
    answer =
        question.cancelIndex >= 0 ? question.cancelIndex : (NSInteger)[question.buttons count] - 1;
  }
  if (question.reply != nil) {
    question.reply((NSUInteger)answer, checked);
  }
  [self scheduleNext];
}

@end
