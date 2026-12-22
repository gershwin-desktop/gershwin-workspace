/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A stand-in for the modal question panels: it records what was asked and
 * answers at once, so a test reads the words of each question without a
 * display. */

#import "GWOperationsQuestion.h"

static NSMutableArray *Asked;
static NSUInteger AnswerIndex;
static BOOL AnswerChecked;

NSMutableArray *GWStubAsked(void)
{
  if (Asked == nil) {
    Asked = [NSMutableArray array];
  }
  return Asked;
}

void GWStubAnswer(NSUInteger index, BOOL checked)
{
  AnswerIndex = index;
  AnswerChecked = checked;
}

@implementation GWOperationsQuestion

+ (void)askTitle:(NSString *)title
            text:(NSString *)text
         buttons:(NSArray *)buttons
     cancelIndex:(NSInteger)cancelIndex
      checkboxes:(NSArray *)checkboxes
          states:(NSArray *)states
           reply:(void (^)(NSUInteger index, NSArray *checked))reply
{
  [GWStubAsked() addObject:@{
    @"title" : title ?: @"",
    @"text" : text ?: @"",
    @"buttons" : buttons ?: @[],
    @"cancelIndex" : @(cancelIndex),
    @"checkboxes" : checkboxes ?: @[]
  }];
  reply(AnswerIndex, [checkboxes count] > 0 ? @[ @(AnswerChecked) ] : @[]);
}

+ (void)askTitle:(NSString *)title
            text:(NSString *)text
         buttons:(NSArray *)buttons
     cancelIndex:(NSInteger)cancelIndex
           reply:(void (^)(NSUInteger index))reply
{
  [self askTitle:title
            text:text
         buttons:buttons
     cancelIndex:cancelIndex
      checkboxes:nil
          states:nil
           reply:^(NSUInteger index, NSArray *checked) {
             reply(index);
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
  [GWStubAsked() addObject:@{ @"title" : title ?: @"", @"text" : text ?: @"", @"tell" : @YES }];
}

+ (void)noteTitle:(NSString *)title text:(NSString *)text
{
  [GWStubAsked() addObject:@{ @"title" : title ?: @"", @"text" : text ?: @"", @"note" : @YES }];
}

+ (BOOL)isAsking
{
  return NO;
}

@end
