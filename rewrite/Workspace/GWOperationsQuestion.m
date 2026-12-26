/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWOperationsQuestion.h"
#import "GWAlert.h"
#import "GWLibraryOffer.h"
#import "GWLocalization.h"
#import "GWPanelMetrics.h"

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
@end

@implementation GWQuestion
@end

static NSMutableArray *Pending;
static BOOL Showing;

@implementation GWOperationsQuestion

+ (void)initialize
{
  if (Pending == nil) {
    Pending = [NSMutableArray array];
  }
}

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
  GWQuestion *question = [[GWQuestion alloc] init];
  question.title = title;
  question.text = text;
  question.buttons = [buttons count] > 0 ? buttons : @[ GWLocalized(@"OK", @"button") ];
  question.cancelIndex = cancelIndex;
  question.checkboxes = checkboxes;
  question.states = states;
  question.reply = reply;
  [Pending addObject:question];
  [self scheduleNext];
}

+ (void)askTitle:(NSString *)title
            text:(NSString *)text
         buttons:(NSArray *)buttons
     cancelIndex:(NSInteger)cancelIndex
           reply:(void (^)(NSUInteger index))reply
{
  void (^done)(NSUInteger) = [reply copy];
  [self askTitle:title
             text:text
          buttons:buttons
      cancelIndex:cancelIndex
       checkboxes:nil
           states:nil
            reply:^(NSUInteger index, NSArray *checked) {
              if (done != nil) {
                done(index);
              }
            }];
}

+ (void)confirmTitle:(NSString *)title
                text:(NSString *)text
             buttons:(NSArray *)buttons
         cancelIndex:(NSInteger)cancelIndex
               reply:(void (^)(NSUInteger index))reply
{
  [self askTitle:title text:text buttons:buttons cancelIndex:cancelIndex reply:reply];
}

+ (void)tellTitle:(NSString *)title text:(NSString *)text
{
  /* A helper program that is not installed is offered (S-SHELL-129). */
  if (GWOfferMissingProgram(title, text)) {
    return;
  }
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
  [Pending addObject:notice];
  [self scheduleNext];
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

/* The checkboxes stacked in the alert's text column, the first on top
 * (S-OPS-408). */
static NSView *CheckboxList(NSArray *titles, NSArray *states, NSMutableArray *boxes)
{
  CGFloat line = GWMetricsRadioLineSpacing;
  NSUInteger count = [titles count];
  NSView *list = [[NSView alloc]
      initWithFrame:NSMakeRect(0, 0, GWMetricsAlertAccessoryWidth, line * (CGFloat)count)];
  for (NSUInteger i = 0; i < count; i++) {
    NSButton *box = [[NSButton alloc]
        initWithFrame:NSMakeRect(0, line * (CGFloat)(count - 1 - i), GWMetricsAlertAccessoryWidth,
                                 GWMetricsRadioButtonSize)];
    [box setButtonType:NSSwitchButton];
    [box setTitle:[titles objectAtIndex:i]];
    [box setFont:[NSFont systemFontOfSize:11]];
    BOOL on = i < [states count] && [[states objectAtIndex:i] boolValue];
    [box setState:on ? NSOnState : NSOffState];
    [list addSubview:box];
    [boxes addObject:box];
  }
  return list;
}

/* One checkbox is the alert's suppression checkbox at the bottom left
 * (S-OPS-101); more are a list below the text (S-OPS-408). */
+ (void)showNext:(id)unused
{
  if (Showing || [Pending count] == 0) {
    return;
  }
  GWQuestion *question = [Pending firstObject];
  [Pending removeObjectAtIndex:0];
  Showing = YES;
  NSArray *titles = question.checkboxes;
  NSMutableArray *boxes = [NSMutableArray array];
  BOOL checked = [titles count] == 1 && [[question.states firstObject] boolValue];
  NSView *list = [titles count] > 1 ? CheckboxList(titles, question.states, boxes) : nil;
  NSUInteger index = GWRunAlertWithAccessory(
      question.title, question.text, question.buttons, question.cancelIndex, question.picture, list,
      [titles count] == 1 ? [titles firstObject] : nil, &checked);
  NSMutableArray *answer = [NSMutableArray array];
  if ([titles count] == 1) {
    [answer addObject:@(checked)];
  }
  for (NSButton *box in boxes) {
    [answer addObject:@([box state] == NSOnState)];
  }
  Showing = NO;
  if (question.reply != nil) {
    question.reply(index, answer);
  }
  [self scheduleNext];
}

@end
