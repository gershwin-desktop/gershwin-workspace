/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-EXT-025: badges are asked for while icons are drawn, so the Git
 * extension looks for working trees off the main thread. */

#import "GWGitExtension.h"
#import "Testing.h"

@interface Host : NSObject <GWExtensionHost> {
@public
  int changes;
}
@end

@implementation Host
- (void)extensionOpenFolder:(NSString *)path
{
}
- (void)extensionCopyPaths:(NSArray *)paths toFolder:(NSString *)folder
{
}
- (void)extensionShowError:(NSString *)message title:(NSString *)title
{
}
- (BOOL)extensionOpenURL:(NSURL *)url
{
  return NO;
}
- (void)extensionOpenTerminalAtFolder:(NSString *)path
{
}
- (void)extensionBadgesDidChange
{
  changes++;
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *repo = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_GitBadge-%d", getpid()]];
  [[NSFileManager defaultManager]
            createDirectoryAtPath:[repo stringByAppendingPathComponent:@".git"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  Host *host = [[Host alloc] init];
  GWGitExtension *git = [[GWGitExtension alloc] init];
  [git extensionDidLoadWithHost:host];

  START_SET("S-EXT-025 a badge never waits for the disk")
  PASS([git extensionBadgeImageForPath:repo] == nil, "nothing is known at the first asking");
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10];
  while (host->changes == 0 && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
  PASS(host->changes == 1, "the icons are drawn again once the tree is found");
  END_SET("S-EXT-025 a badge never waits for the disk")

  [[NSFileManager defaultManager] removeItemAtPath:repo error:NULL];
  [git release];
  [host release];
  [pool release];
  return 0;
}
