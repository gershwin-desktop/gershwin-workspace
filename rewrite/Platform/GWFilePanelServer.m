/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFilePanelServer.h"

#import <Foundation/NSPortCoder.h>

#if !defined(_WIN32)
#include <errno.h>
#include <signal.h>
#endif

/* At most this many callers wait for their panels at a time. */
static const NSUInteger GWFilePanelMaxWaiting = 32;

/* In the thread dictionary of a serving thread that has handed the
 * connection on and ends after its request. */
static NSString *const GWFilePanelHandedOn = @"GWFilePanelHandedOn";

static BOOL IsString(id value)
{
  return [value isKindOfClass:[NSString class]];
}

static BOOL IsNumber(id value)
{
  return [value isKindOfClass:[NSNumber class]];
}

static BOOL IsStringArray(id value)
{
  if (![value isKindOfClass:[NSArray class]]) {
    return NO;
  }
  for (id element in value) {
    if (!IsString(element)) {
      return NO;
    }
  }
  return YES;
}

/* The entries of value that are dictionaries, each cut down by keep;
 * entries keep answers nil for are left out. */
static NSArray *Entries(id value, NSDictionary * (^keep)(NSDictionary *entry))
{
  NSMutableArray *entries = [NSMutableArray array];

  if (![value isKindOfClass:[NSArray class]]) {
    return nil;
  }
  for (id entry in value) {
    NSDictionary *kept = [entry isKindOfClass:[NSDictionary class]] ? keep(entry) : nil;
    if (kept != nil) {
      [entries addObject:kept];
    }
  }
  return entries;
}

static NSDictionary *Filter(NSDictionary *entry)
{
  NSMutableDictionary *filter = [NSMutableDictionary dictionary];
  id name = [entry objectForKey:@"Name"];
  id patterns = [entry objectForKey:@"Patterns"];
  id types = [entry objectForKey:@"MIMETypes"];

  [filter setObject:IsString(name) ? name : @"" forKey:@"Name"];
  [filter setObject:IsStringArray(patterns) ? patterns : @[] forKey:@"Patterns"];
  [filter setObject:IsStringArray(types) ? types : @[] forKey:@"MIMETypes"];
  return filter;
}

static NSDictionary *Option(NSDictionary *entry)
{
  id identifier = [entry objectForKey:@"ID"];
  id label = [entry objectForKey:@"Label"];

  if (!IsString(identifier)) {
    return nil;
  }
  return @{ @"ID" : identifier, @"Label" : IsString(label) ? label : identifier };
}

static NSDictionary *Choice(NSDictionary *entry)
{
  NSMutableDictionary *choice = [NSMutableDictionary dictionary];
  id identifier = [entry objectForKey:@"ID"];
  id label = [entry objectForKey:@"Label"];
  id value = [entry objectForKey:@"Default"];
  NSArray *options = Entries([entry objectForKey:@"Options"], ^(NSDictionary *option) {
    return Option(option);
  });

  if (!IsString(identifier)) {
    return nil;
  }
  [choice setObject:identifier forKey:@"ID"];
  [choice setObject:IsString(label) ? label : identifier forKey:@"Label"];
  /* No options: a checkbox. */
  if ([options count] > 0) {
    [choice setObject:options forKey:@"Options"];
  }
  if (IsString(value)) {
    [choice setObject:value forKey:@"Default"];
  }
  return choice;
}

NSDictionary *GWFilePanelNormalizedRequest(id request)
{
  NSMutableDictionary *normalized = [NSMutableDictionary dictionary];
  NSString *mode;
  NSArray *filters, *choices;

  if (![request isKindOfClass:[NSDictionary class]]) {
    return nil;
  }
  mode = [request objectForKey:@"Mode"];
  if (!IsString([request objectForKey:@"RequestID"]) ||
      ![@[ @"Open", @"Save", @"ChooseFolder" ] containsObject:mode]) {
    return nil;
  }
  for (NSString *key in @[ @"RequestID", @"Mode", @"Title", @"Prompt", @"Name", @"AppName" ]) {
    id value = [request objectForKey:key];
    if (IsString(value)) {
      [normalized setObject:value forKey:key];
    }
  }
  for (NSString *key in @[ @"Folder", @"File" ]) {
    id value = [request objectForKey:key];
    if (IsString(value) && [value isAbsolutePath]) {
      [normalized setObject:value forKey:key];
    }
  }
  for (NSString *key in
       @[ @"AllowsMultiple", @"CanChooseFolders", @"ConfirmOverwrite", @"ParentWindow", @"PID" ]) {
    id value = [request objectForKey:key];
    if (IsNumber(value)) {
      [normalized setObject:value forKey:key];
    }
  }
  filters = Entries([request objectForKey:@"Filters"], ^(NSDictionary *entry) {
    return Filter(entry);
  });
  if ([filters count] > 0) {
    id current = [request objectForKey:@"CurrentFilter"];
    [normalized setObject:filters forKey:@"Filters"];
    if (IsNumber(current) && [current integerValue] >= 0 &&
        (NSUInteger)[current integerValue] < [filters count]) {
      [normalized setObject:current forKey:@"CurrentFilter"];
    }
  }
  choices = Entries([request objectForKey:@"Choices"], ^(NSDictionary *entry) {
    return Choice(entry);
  });
  if ([choices count] > 0) {
    [normalized setObject:choices forKey:@"Choices"];
  }
  if ([mode isEqual:@"Save"] && [normalized objectForKey:@"ConfirmOverwrite"] == nil) {
    [normalized setObject:@YES forKey:@"ConfirmOverwrite"];
  }
  return normalized;
}

NSDictionary *GWFilePanelNormalizedReply(id reply)
{
  NSMutableDictionary *normalized = [NSMutableDictionary dictionary];
  NSMutableArray *paths = [NSMutableArray array];
  id current, choices;

  if (![reply isKindOfClass:[NSDictionary class]] ||
      ![[reply objectForKey:@"Result"] isEqual:@"OK"]) {
    return @{ @"Result" : @"Cancel" };
  }
  for (id path in [reply objectForKey:@"Paths"]) {
    if (IsString(path) && [path isAbsolutePath]) {
      [paths addObject:path];
    }
  }
  if ([paths count] == 0) {
    return @{ @"Result" : @"Cancel" };
  }
  [normalized setObject:@"OK" forKey:@"Result"];
  [normalized setObject:paths forKey:@"Paths"];
  current = [reply objectForKey:@"CurrentFilter"];
  if (IsNumber(current)) {
    [normalized setObject:current forKey:@"CurrentFilter"];
  }
  choices = [reply objectForKey:@"Choices"];
  if ([choices isKindOfClass:[NSDictionary class]] && [choices count] > 0) {
    [normalized setObject:choices forKey:@"Choices"];
  }
  return normalized;
}

NSString *GWFilePanelServerNameIn(NSDictionary *environment)
{
  NSString *name = [environment objectForKey:GWFilePanelServerNameVariable];

  return [name length] > 0 ? name : GWFilePanelServerName;
}

/* S-PLAT-712: the reply as it goes back.  The documented protocol asks
 * for a bycopy result, but the Distributed Objects of the toolkit send a
 * returned dictionary by reference whatever the declaration says, and every
 * look into it would be another round trip to a server that may be gone by
 * then.  This dictionary always travels as a plain dictionary copy, with
 * everything in it copied too. */
@interface GWFilePanelReply : NSDictionary
- (instancetype)initWithReply:(NSDictionary *)reply;
@end

@implementation GWFilePanelReply {
  NSDictionary *_reply;
}

- (instancetype)initWithReply:(NSDictionary *)reply
{
  self = [super init];
  if (self != nil) {
    _reply = [reply copy];
  }
  return self;
}

- (NSUInteger)count
{
  return [_reply count];
}

- (id)objectForKey:(id)key
{
  return [_reply objectForKey:key];
}

- (NSEnumerator *)keyEnumerator
{
  return [_reply keyEnumerator];
}

- (Class)classForPortCoder
{
  return [NSDictionary class];
}

- (id)replacementObjectForPortCoder:(NSPortCoder *)coder
{
  return self;
}

/* The layout the toolkit's dictionaries decode: the count, then each key
 * and its value. */
- (void)encodeWithCoder:(NSCoder *)coder
{
  unsigned count = (unsigned)[_reply count];

  if ([coder allowsKeyedCoding] || ![coder isKindOfClass:[NSPortCoder class]]) {
    [_reply encodeWithCoder:coder];
    return;
  }
  [coder encodeValueOfObjCType:@encode(unsigned) at:&count];
  for (id key in _reply) {
    [(NSPortCoder *)coder encodeBycopyObject:key];
    [(NSPortCoder *)coder encodeBycopyObject:[_reply objectForKey:key]];
  }
}

@end

/* One request from its arrival to its reply. */
@interface GWFilePanelPending : NSObject
@property (nonatomic, strong) NSDictionary *request;
@property (nonatomic, readonly) NSCondition *condition;
/* Set once, under the condition. */
@property (nonatomic, strong) NSDictionary *reply;
/* Main thread only. */
@property (nonatomic) BOOL presented;
@property (nonatomic) BOOL cancelled;
@end

@implementation GWFilePanelPending
- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _condition = [[NSCondition alloc] init];
  }
  return self;
}
@end

@implementation GWFilePanelServer {
  __weak id<GWFilePanelPresenter> _presenter;
  NSConnection *_connection;
  NSLock *_lock;
  /* RequestID -> GWFilePanelPending, under _lock. */
  NSMutableDictionary *_pending;
  /* Set by a new serving thread once it listens, under _lock. */
  NSCondition *_listening;
  BOOL _stopped;
}

- (instancetype)initWithPresenter:(id<GWFilePanelPresenter>)presenter
{
  self = [super init];
  if (self != nil) {
    _presenter = presenter;
    _lock = [[NSLock alloc] init];
    _pending = [[NSMutableDictionary alloc] init];
    _listening = [[NSCondition alloc] init];
  }
  return self;
}

- (BOOL)vendWithName:(NSString *)name
{
  NSConnection *connection;

  if (_connection != nil) {
    return YES;
  }
  connection = [[NSConnection alloc] init];
  [connection setRootObject:self];
  if (![connection registerName:name]) {
    [connection invalidate];
    return NO;
  }
  /* Requests are taken by a serving thread: the main thread shows the
   * panels and must never wait for a caller. */
  [connection enableMultipleThreads];
  _connection = connection;
  _stopped = NO;
  [self startListening];
  [connection removeRunLoop:[NSRunLoop currentRunLoop]];
  return YES;
}

/* S-PLAT-713: exactly one thread listens for requests.  A request that
 * waits for its panel keeps its thread, so that thread first hands the
 * listening on to a new one; it would otherwise answer later requests in
 * a nested run loop, and a program whose panel closed first would wait for
 * the panels opened after it.  Two threads never listen to the port at
 * once, which the port does not survive.  Returns once the new thread
 * listens. */
- (void)startListening
{
  NSConnection *connection = _connection;

  [_listening lock];
  [NSThread detachNewThreadSelector:@selector(serve:) toTarget:self withObject:connection];
  [_listening wait];
  [_listening unlock];
}

- (void)serve:(NSConnection *)connection
{
  @autoreleasepool {
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    NSMutableDictionary *state = [[NSThread currentThread] threadDictionary];

    [connection addRunLoop:loop];
    [_listening lock];
    [_listening signal];
    [_listening unlock];
    while (!_stopped && [connection isValid] && [state objectForKey:GWFilePanelHandedOn] == nil) {
      @autoreleasepool {
        [loop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:1]];
      }
    }
  }
}

/* On the listening thread, before it waits for a panel. */
- (void)handOn
{
  NSConnection *connection = _connection;
  NSRunLoop *loop = [NSRunLoop currentRunLoop];

  [self startListening];
  [connection removeRunLoop:loop];
  for (NSConnection *child in [NSConnection allConnections]) {
    if ([child rootObject] == self) {
      [child removeRunLoop:loop];
    }
  }
  [[[NSThread currentThread] threadDictionary] setObject:@YES forKey:GWFilePanelHandedOn];
}

- (void)stop
{
  NSArray *waiting;
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:2];
  NSUInteger left;

  if (_connection == nil) {
    return;
  }
  _stopped = YES;
  [_connection registerName:nil];
  [_lock lock];
  waiting = [_pending allValues];
  [_lock unlock];
  for (GWFilePanelPending *pending in waiting) {
    if (pending.presented) {
      [_presenter dismissFilePanel:[pending.request objectForKey:@"RequestID"]];
    }
    [self complete:pending reply:nil];
  }
  /* The waiting callers get their Cancel before the connection goes. */
  do {
    [_lock lock];
    left = [_pending count];
    [_lock unlock];
    if (left > 0) {
      [NSThread sleepForTimeInterval:0.01];
    }
  } while (left > 0 && [limit timeIntervalSinceNow] > 0);
  [_connection invalidate];
  _connection = nil;
}

- (bycopy NSDictionary *)runFilePanel:(bycopy NSDictionary *)request
{
  NSDictionary *normalized = GWFilePanelNormalizedRequest(request);
  GWFilePanelPending *pending;
  NSString *identifier;
  NSDictionary *reply;
  BOOL dismissed = NO;
  int pid;

  if (normalized == nil || _stopped) {
    return [[GWFilePanelReply alloc] initWithReply:GWFilePanelNormalizedReply(nil)];
  }
  identifier = [normalized objectForKey:@"RequestID"];
  pid = [[normalized objectForKey:@"PID"] intValue];
  pending = [[GWFilePanelPending alloc] init];
  pending.request = normalized;
  [_lock lock];
  /* The same request twice at a time would have two panels and one
   * answer. */
  if ([_pending objectForKey:identifier] != nil || [_pending count] >= GWFilePanelMaxWaiting) {
    [_lock unlock];
    return [[GWFilePanelReply alloc] initWithReply:GWFilePanelNormalizedReply(nil)];
  }
  [_pending setObject:pending forKey:identifier];
  [_lock unlock];
  [self handOn];

  [self performSelectorOnMainThread:@selector(present:) withObject:pending waitUntilDone:NO];
  [pending.condition lock];
  while (pending.reply == nil) {
    if (![pending.condition waitUntilDate:[NSDate dateWithTimeIntervalSinceNow:1]] && !dismissed &&
        [self callerGone:pid]) {
      /* A program that ended has no use for its panel. */
      dismissed = YES;
      [self performSelectorOnMainThread:@selector(dismiss:) withObject:pending waitUntilDone:NO];
    }
  }
  reply = [[GWFilePanelReply alloc] initWithReply:pending.reply];
  [pending.condition unlock];

  [_lock lock];
  [_pending removeObjectForKey:identifier];
  [_lock unlock];
  return reply;
}

- (BOOL)callerGone:(int)pid
{
#if !defined(_WIN32)
  return pid > 0 && kill(pid, 0) != 0 && errno == ESRCH;
#else
  return NO;
#endif
}

- (oneway void)cancelFilePanel:(bycopy NSString *)requestID
{
  GWFilePanelPending *pending = nil;

  if (IsString(requestID)) {
    [_lock lock];
    pending = [_pending objectForKey:requestID];
    [_lock unlock];
  }
  if (pending != nil) {
    [self performSelectorOnMainThread:@selector(dismiss:) withObject:pending waitUntilDone:NO];
  }
}

/* Main thread. */
- (void)present:(GWFilePanelPending *)pending
{
  id<GWFilePanelPresenter> presenter = _presenter;

  if (pending.cancelled || presenter == nil || _stopped) {
    [self complete:pending reply:nil];
    return;
  }
  pending.presented = YES;
  [presenter presentFilePanel:pending.request
                       finish:^(NSDictionary *reply) {
                         [self complete:pending reply:reply];
                       }];
}

/* Main thread.  A cancel can overtake the request it cancels. */
- (void)dismiss:(GWFilePanelPending *)pending
{
  if (!pending.presented) {
    pending.cancelled = YES;
    return;
  }
  [_presenter dismissFilePanel:[pending.request objectForKey:@"RequestID"]];
}

- (void)complete:(GWFilePanelPending *)pending reply:(NSDictionary *)reply
{
  [pending.condition lock];
  if (pending.reply == nil) {
    pending.reply = GWFilePanelNormalizedReply(reply);
    [pending.condition broadcast];
  }
  [pending.condition unlock];
}

@end
