/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_AppImageLoadCost.m - The AppImage icon provider installs its method
 * swaps from +load, before main.  Sending a message to FSNodeRep there ran
 * its +initialize, which builds the shared FSNodeRep (theme icons, the
 * extended info modules) before the application even exists: about 50 ms
 * of work ahead of everything Workspace does at launch.  The swaps must be
 * in place without that.
 *
 * FSNodeRep's shared instance loads the .extinfo bundles, so a loaded one
 * before main is the trace of an early +initialize. */

#if defined(GW_NO_SQUASHFS)
#import <Foundation/Foundation.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  NSLog(@"libsquashfs is not installed, so Workspace is built without "
        @"AppImage support and there is nothing to test");
  [arp release];
  return 0;
}
#else
/* dladdr() and Dl_info are GNU extensions in glibc's dlfcn.h. */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#import "Testing.h"
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

#include <dlfcn.h>

#include "../../Workspace/AppImageIconProvider.m"

int main(void);

static BOOL extendedInfoModuleLoaded(void)
{
  NSEnumerator *e = [[NSBundle allBundles] objectEnumerator];
  NSBundle *bundle;

  while ((bundle = [e nextObject]) != nil) {
    if ([[[bundle bundlePath] pathExtension] isEqual:@"extinfo"] && [bundle isLoaded]) {
      return YES;
    }
  }
  return NO;
}

/* Whether the method that answers sel on cls is the provider's, which is
 * compiled into this executable, rather than the original in FSNode or
 * AppKit. */
static BOOL answeredByProvider(Class cls, SEL sel)
{
  Dl_info method;
  Dl_info executable;

  if (dladdr((void *)method_getImplementation(class_getInstanceMethod(cls, sel)), &method) == 0 ||
      dladdr((void *)&main, &executable) == 0) {
    return NO;
  }
  return method.dli_fbase == executable.dli_fbase;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  BOOL earlyModules = extendedInfoModuleLoaded();
  Class nodeRep = objc_getClass("FSNodeRep");

  PASS(earlyModules == NO, "no FSNodeRep was built before main");
  PASS(answeredByProvider(nodeRep, @selector(iconOfSize:forNode:)),
       "FSNodeRep's icon lookup goes through the AppImage provider");
  PASS(answeredByProvider(objc_getClass("FSNIcon"), @selector(drawRect:)),
       "FSNIcon draws through the AppImage provider");
  PASS(answeredByProvider(objc_getClass("NSWorkspace"), @selector(iconForFile:)),
       "NSWorkspace's icon lookup goes through the AppImage provider");

  [nodeRep sharedInstance];
  PASS(extendedInfoModuleLoaded(),
       "building FSNodeRep loads the extended info modules, so the first check can fail");

  [arp release];
  return 0;
}
#endif /* GW_NO_SQUASHFS */
