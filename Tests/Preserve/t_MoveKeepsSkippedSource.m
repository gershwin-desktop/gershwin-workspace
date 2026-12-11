/* t_MoveKeepsSkippedSource.m - a move across filesystems in which the user
 * skipped a file that could not be copied keeps its source: the skipped
 * file exists nowhere else.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "GWMetadataCopier.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

/* A mover that behaves as if source and destination were on different
 * filesystems, as one machine rarely has two to hand. */
@interface CrossFSCopier : GWMetadataCopier
@end
@implementation CrossFSCopier
- (BOOL)isRenameFromPath:(NSString *)s toPath:(NSString *)d
{
  return NO;
}
@end

/* Copies, then reports one file it could not copy, as a copy does that
 * meets an unreadable file; the handler's answer decides whether the copy
 * went on without it. */
@interface FailingFileManager : NSFileManager
@end
@implementation FailingFileManager
- (BOOL)copyPath:(NSString *)src toPath:(NSString *)dst handler:(id)handler
{
  NSString *bad = [src stringByAppendingPathComponent:@"unreadable"];

  if (![super copyPath:src toPath:dst handler:handler]) {
    return NO;
  }
  return [handler fileManager:self
      shouldProceedAfterError:@{ @"Path" : bad, @"Error" : @"Permission denied" }];
}
@end

/* Skips every error and answers whether the source may go. */
@interface SkippingHandler : NSObject <GWMoveSourceGuard> {
@public
  BOOL mayRemove;
}
@end
@implementation SkippingHandler
- (BOOL)fileManager:(NSFileManager *)fm shouldProceedAfterError:(NSDictionary *)info
{
  return YES;
}
- (BOOL)metadataCopier:(GWMetadataCopier *)copier mayRemoveSourceOfPath:(NSString *)path
{
  return mayRemove;
}
@end

static NSString *makeFolder(NSString *root, NSString *name)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [root stringByAppendingPathComponent:name];

  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createFileAtPath:[dir stringByAppendingPathComponent:@"kept"]
              contents:[@"data" dataUsingEncoding:NSUTF8StringEncoding]
            attributes:nil];
  return dir;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_mkss_%d", getpid()]];
  CrossFSCopier *copier = [[CrossFSCopier new] autorelease];
  SkippingHandler *handler = [[SkippingHandler new] autorelease];
  FailingFileManager *failing = [[FailingFileManager new] autorelease];
  NSString *src;
  NSString *dst;
  NSError *error = nil;

  [copier setFileManager:failing];

  handler->mayRemove = NO;
  src = makeFolder(root, @"a");
  dst = [root stringByAppendingPathComponent:@"a moved"];
  PASS([copier moveItemAtPath:src toPath:dst handler:handler metadataError:&error] == NO,
       "a move with a skipped file does not report the item as moved");
  PASS([fm fileExistsAtPath:[src stringByAppendingPathComponent:@"kept"]],
       "a move with a skipped file keeps its source");
  PASS([fm fileExistsAtPath:[dst stringByAppendingPathComponent:@"kept"]],
       "what could be copied is at the destination");

  handler->mayRemove = YES;
  src = makeFolder(root, @"b");
  dst = [root stringByAppendingPathComponent:@"b moved"];
  PASS([copier moveItemAtPath:src toPath:dst handler:handler metadataError:&error],
       "a move the handler lets complete reports the item as moved");
  PASS([fm fileExistsAtPath:src] == NO, "a complete move removes its source");

  [fm removeFileAtPath:root handler:nil];
  [arp release];
  return 0;
}
