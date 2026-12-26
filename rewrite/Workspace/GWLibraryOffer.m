/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLibraryOffer.h"
#import "GWAlert.h"
#import "GWExternalTool.h"
#import "GWLauncher.h"
#import "GWLocalization.h"
#import <AppKit/AppKit.h>
#import <GWCoreServices/GWMissingProgram.h>
#import <GWPlatform/GWPlatform.h>

/* PackageManager's installer: given a request file, it installs what the
 * request lists and quits. */
static NSString *const InstallerName = @"OnDemand";

/* How long the system's file search may take for one library. */
static const NSTimeInterval SearchSeconds = 60;

static NSArray * (^Resolver)(NSString *) = nil;
static BOOL (^QuestionHandler)(NSString *, NSString *, NSString *) = nil;
static BOOL (^HandOffHandler)(NSString *) = nil;

@implementation GWLibraryOffer

+ (void)setResolver:(NSArray * (^)(NSString *))resolver
{
  Resolver = [resolver copy];
}

+ (void)setQuestionHandler:(BOOL (^)(NSString *, NSString *, NSString *))handler
{
  QuestionHandler = [handler copy];
}

+ (void)setHandOffHandler:(BOOL (^)(NSString *))handler
{
  HandOffHandler = [handler copy];
}

+ (void)offerLibraries:(NSArray *)libraries forProgram:(NSString *)name atPath:(NSString *)path
{
  NSMutableDictionary *job = [NSMutableDictionary dictionary];
  [job setObject:[libraries copy] forKey:@"libraries"];
  [job setObject:name ?: @"" forKey:@"name"];
  if (path != nil) {
    [job setObject:path forKey:@"path"];
  }
  /* The bundle is read and the system searched off the main thread: the
   * search reads the package lists, which takes seconds. */
  [NSThread detachNewThreadSelector:@selector(prepare:) toTarget:self withObject:job];
}

+ (BOOL)offerTitle:(NSString *)title text:(NSString *)text
{
  NSString *program = GWMissingProgramInText(text);
  if (program == nil) {
    return NO;
  }
  NSMutableDictionary *job = [NSMutableDictionary dictionary];
  [job setObject:@[ program ] forKey:@"programs"];
  [job setObject:program forKey:@"name"];
  [job setObject:title ?: @"" forKey:@"title"];
  [job setObject:text forKey:@"text"];
  [NSThread detachNewThreadSelector:@selector(prepare:) toTarget:self withObject:job];
  return YES;
}

/* The packages the system's file search finds for the file: a library,
 * or a program when program is YES. */
+ (NSArray *)providersOf:(NSString *)file program:(BOOL)program
{
  if (Resolver != nil) {
    return Resolver(file) ?: @[];
  }
  GWPackageSystem system = GWPackageSystemCurrent();
  NSArray *query = program ? GWProgramProviderQuery(file, system) : GWProviderQuery(file, system);
  NSString *tool = query != nil ? GWFindTool([query firstObject]) : nil;
  if (tool == nil) {
    return @[];
  }
  NSArray *arguments = [query subarrayWithRange:NSMakeRange(1, [query count] - 1)];
  return GWProvidersInQueryOutput(GWToolOutput(tool, arguments, SearchSeconds), system);
}

/* On the worker: the request, written where the installer can read it. */
+ (void)prepare:(NSMutableDictionary *)job
{
  @autoreleasepool {
    NSString *bundle = GWApplicationBundleOfProgram([job objectForKey:@"path"]);
    NSString *declared = [bundle stringByAppendingPathComponent:@"Resources/Dependencies.plist"];
    NSDictionary *dependencies =
        declared != nil ? [NSDictionary dictionaryWithContentsOfFile:declared] : nil;
    /* An application that declares what it needs is taken at its word, as
     * PackageManager does when it starts; the search is for the rest. */
    NSMutableArray *found = [NSMutableArray array];
    if ([GWPackagesOfRequest(dependencies) count] == 0) {
      for (NSString *library in [job objectForKey:@"libraries"]) {
        [found addObjectsFromArray:[self providersOf:library program:NO]];
      }
      for (NSString *program in [job objectForKey:@"programs"]) {
        [found addObjectsFromArray:[self providersOf:program program:YES]];
      }
    }
    NSDictionary *request = GWPackageRequest(dependencies, found);
    NSArray *packages = GWPackagesOfRequest(request);
    if ([packages count] > 0) {
      NSString *folder =
          [NSTemporaryDirectory() stringByAppendingPathComponent:@"WorkspacePackageRequests"];
      [[NSFileManager defaultManager] createDirectoryAtPath:folder
                                withIntermediateDirectories:YES
                                                 attributes:nil
                                                      error:NULL];
      NSString *file = GWPackageRequestPath(folder, [job objectForKey:@"name"]);
      if ([request writeToFile:file atomically:YES]) {
        [job setObject:file forKey:@"request"];
        [job setObject:packages forKey:@"packages"];
      }
    }
    [self performSelectorOnMainThread:@selector(schedule:) withObject:job waitUntilDone:NO];
  }
}

/* The alert comes from a timer in the default mode, like every alert of
 * the launcher (S-SHELL-124). */
+ (void)schedule:(NSDictionary *)job
{
  [NSTimer scheduledTimerWithTimeInterval:0
                                   target:self
                                 selector:@selector(ask:)
                                 userInfo:job
                                  repeats:NO];
}

/* Answers YES when the user chose action; with no action the alert only
 * tells. */
+ (BOOL)askMessage:(NSString *)message information:(NSString *)information action:(NSString *)action
{
  if (QuestionHandler != nil) {
    return QuestionHandler(message, information, action);
  }
  if (action == nil) {
    GWShowAlert(message, information);
    return NO;
  }
  /* Installing is what the user came for, so it is the default. */
  NSArray *buttons = @[ action, GWLocalized(@"Cancel", @"button") ];
  return GWRunAlert(message, information, buttons, 1) == 0;
}

+ (void)ask:(NSTimer *)timer
{
  NSDictionary *job = [timer userInfo];
  NSString *name = [job objectForKey:@"name"];
  NSArray *packages = [job objectForKey:@"packages"];
  /* A helper program's alert keeps the words of whoever needed it. */
  NSString *message = [job objectForKey:@"title"];
  NSString *needs = [job objectForKey:@"text"];
  if (message == nil) {
    message = [NSString
        stringWithFormat:GWLocalized(@"\"%@\" cannot be opened because software it needs is "
                                     @"missing.",
                                     @"alert: program name"),
                         name];
    needs = [NSString
        stringWithFormat:GWLocalized(@"It needs %@, which cannot be found on this computer.",
                                     @"alert: the missing libraries"),
                         [[job objectForKey:@"libraries"] componentsJoinedByString:@", "]];
  }
  if ([packages count] == 0) {
    NSString *unknown = GWLocalized(@"No package that provides it is known.", @"alert");
    [self askMessage:message
         information:[NSString stringWithFormat:@"%@\n\n%@", needs, unknown]
              action:nil];
    return;
  }
  NSString *offer = [NSString
      stringWithFormat:GWLocalized(@"PackageManager can install %@.", @"alert: package names"),
                       [packages componentsJoinedByString:@", "]];
  if (![self askMessage:message
            information:[NSString stringWithFormat:@"%@\n\n%@", needs, offer]
                 action:GWLocalized(@"Install", @"button")]) {
    return;
  }
  NSString *request = [job objectForKey:@"request"];
  BOOL taken = HandOffHandler != nil
                   ? HandOffHandler(request)
                   : [GWLauncher launchApplication:InstallerName arguments:@[ request ]];
  if (!taken) {
    [self askMessage:GWLocalized(@"PackageManager cannot be found.", @"alert")
         information:GWLocalized(@"Its installer, OnDemand, is not installed on this computer.",
                                 @"alert")
              action:nil];
  }
}

@end
