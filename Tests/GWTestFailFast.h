/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Makes an uncaught exception in a test tool fail fast and visibly: the
 * exception is printed to stderr and the tool exits with status 1, which
 * gnustep-tests reports as "Failed file: ... aborted without running all
 * tests!" (Tests/run-suites.sh then prints the log of that file).
 *
 * Without this, a tool that links AppKit never exits. -[NSApplication init]
 * replaces the uncaught exception handler with one that shows a modal
 * "Critical Error in <tool>" panel (GSRunExceptionPanel, drawn by the theme)
 * and waits for a click that never comes, until the gnustep-tests timeout
 * kills the tool, with the exception hidden in the panel.
 *
 * Tests/GNUmakefile.super force-includes this header into the main file of
 * every test tool, so no test has to include it. The include guard keeps a
 * test that includes it as well from defining the category twice. */

#ifndef GW_TEST_FAIL_FAST_H
#define GW_TEST_FAIL_FAST_H

#ifdef __OBJC__

#import <Foundation/Foundation.h>
#include <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int gwTestFailFastReporting = 0;
static IMP gwTestFailFastAppInit = NULL;

__attribute__((unused)) static void gwTestFailFastHandler(NSException *exception)
{
  /* An exception while describing the first one must not come back here. */
  if (gwTestFailFastReporting) {
    fputs("FATAL: another exception while reporting an uncaught exception\n", stderr);
    _exit(EXIT_FAILURE);
  }
  gwTestFailFastReporting = 1;

  /* The exception can come from code that runs without a pool. The pool is
   * never drained: the process ends below. */
  [NSAutoreleasePool new];
  @try {
    fprintf(stderr, "FATAL: uncaught exception in %s\n%s: %s\n",
            [[[NSProcessInfo processInfo] processName] UTF8String], [[exception name] UTF8String],
            [[exception reason] UTF8String]);
    if ([exception userInfo] != nil) {
      fprintf(stderr, "userInfo: %s\n", [[[exception userInfo] description] UTF8String]);
    }
    for (NSString *frame in [exception callStackSymbols]) {
      fprintf(stderr, "  %s\n", [frame UTF8String]);
    }
  }
  @catch (id inner) {
    fputs("FATAL: uncaught exception (could not be described)\n", stderr);
  }

  /* _exit, not exit: atexit handlers and the AppKit teardown could block or
   * raise again, and the exception may come from a secondary thread. */
  fflush(NULL);
  _exit(EXIT_FAILURE);
}

/* -[NSApplication init] installs the AppKit handler (the alert panel), so the
 * test handler is installed again right after it. */
__attribute__((unused)) static id gwTestFailFastApplicationInit(id app, SEL cmd)
{
  id result = ((id(*)(id, SEL))gwTestFailFastAppInit)(app, cmd);

  NSSetUncaughtExceptionHandler(gwTestFailFastHandler);
  return result;
}

/* +load, not a C constructor: a constructor can run before the runtime has
 * set up the tool's classes (with the GCC runtime NSApplication then has no
 * methods yet). */
@interface NSObject (GWTestFailFast)
@end

@implementation NSObject (GWTestFailFast)
+ (void)load
{
  Class appClass;
  Method init;

  NSSetUncaughtExceptionHandler(gwTestFailFastHandler);

  /* Looked up by name: Foundation-only tools do not link AppKit. */
  appClass = objc_getClass("NSApplication");
  if (appClass == Nil) {
    return;
  }

  /* +initialize first: with the GCC runtime, changing a method of a class
   * whose dispatch table is not installed yet also changed -init of other
   * classes (NSAutoreleasePool). */
  [appClass class];

  /* Only NSApplication's own -init; replacing an inherited one would change
   * -[NSObject init] for every class. */
  init = class_getInstanceMethod(appClass, @selector(init));
  if (init == NULL ||
      init == class_getInstanceMethod(class_getSuperclass(appClass), @selector(init))) {
    fputs("FATAL: GWTestFailFast.h: NSApplication has no -init of its own to hook; an uncaught "
          "exception would show an alert panel instead of failing the test\n",
          stderr);
    _exit(EXIT_FAILURE);
  }
  gwTestFailFastAppInit = method_setImplementation(init, (IMP)gwTestFailFastApplicationInit);
}
@end

#endif /* __OBJC__ */

#endif /* GW_TEST_FAIL_FAST_H */
