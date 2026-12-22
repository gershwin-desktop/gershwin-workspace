/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What opening an alias and Show Original do (S-ALIAS-204, S-ALIAS-205),
 * and how Make Alias groups its items (S-ALIAS-201).  The commands are the
 * application's own source; the engine and the windows are stand-ins. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWAliasCommands.h"
#import "GWImageDrawing.h"
#import "GWLinkArrow.h"
#import "GWOperations.h"
#import "Testing.h"
#import <GWCore/GWCore.h>

extern NSMutableArray *GWStubAsked(void);
extern NSMutableArray *GWStubStartedRequests(void);

/* Remembers where Show Original asked to select. */
@interface Shower : NSObject <GWOperationsHost>
@property (nonatomic, retain) NSMutableArray *shown;
@end

@implementation Shower
@synthesize shown;
- (id)init
{
  self = [super init];
  if (self != nil) {
    self.shown = [NSMutableArray array];
  }
  return self;
}
- (void)dealloc
{
  [shown release];
  [super dealloc];
}
- (void)operationsShowItems:(NSArray *)names inFolder:(NSString *)folder
{
  [shown addObject:@[ names, folder ]];
}
- (void)operationsDidStartTrashingPaths:(NSArray *)paths
{
}
@end

static void WriteText(NSString *path, NSString *text)
{
  [text writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_AliasCommands-%d",
                                                                (int)getpid()]]
      stringByStandardizingPath];
  NSString *folder = [root stringByAppendingPathComponent:@"Folder"];
  NSString *file = [root stringByAppendingPathComponent:@"report.txt"];
  NSString *fileAlias = [root stringByAppendingPathComponent:@"report alias.txt"];
  NSString *folderAlias = [root stringByAppendingPathComponent:@"Folder alias"];
  NSString *lostAlias = [root stringByAppendingPathComponent:@"lost alias.txt"];
  NSString *plain = [root stringByAppendingPathComponent:@"plain.txt"];
  NSString *lost = [root stringByAppendingPathComponent:@"lost.txt"];
  NSError *error = nil;

  [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
  WriteText(file, @"x");
  WriteText(plain, @"y");
  WriteText(lost, @"z");
  PASS([GWAlias makeAliasOfPath:file atPath:fileAlias error:&error] &&
           [GWAlias makeAliasOfPath:folder atPath:folderAlias error:&error] &&
           [GWAlias makeAliasOfPath:lost atPath:lostAlias error:&error],
       "the fixture aliases are made");
  [fm removeItemAtPath:lost error:NULL];

  START_SET("S-ALIAS-204 opening an alias opens its original")
  {
    NSArray *items = @[
      [GWItem itemAtPath:plain], [GWItem itemAtPath:fileAlias], [GWItem itemAtPath:folderAlias]
    ];
    NSArray *opened = GWItemsOpeningAliases(items);

    PASS([opened count] == 3, "every item with an original is opened");
    PASS_EQUAL([[opened objectAtIndex:0] path], plain, "an ordinary item is opened as itself");
    PASS_EQUAL([[opened objectAtIndex:1] path], file, "an alias of a file opens the file");
    GWItem *third = [opened objectAtIndex:2];
    PASS(third.kind == GWItemKindFolder && [third.path isEqual:folder],
         "an alias of a folder opens as the folder");
  }
  [GWStubAsked() removeAllObjects];
  {
    NSArray *opened = GWItemsOpeningAliases(@[ [GWItem itemAtPath:lostAlias] ]);
    NSDictionary *alert = [GWStubAsked() lastObject];

    PASS([opened count] == 0, "an alias without an original opens nothing");
    PASS([GWStubAsked() count] == 1 &&
             [[alert objectForKey:@"title"]
                 isEqual:@"The alias \u201Clost alias.txt\u201D could not be opened, because "
                         @"the original item cannot be found."],
         "and says so in an alert");
  }
  END_SET("S-ALIAS-204 opening an alias opens its original")

  START_SET("S-ALIAS-205 Show Original")
  {
    Shower *shower = [[Shower new] autorelease];
    GWOperations *engine = [GWOperations sharedOperations];

    engine.host = shower;
    [GWStubAsked() removeAllObjects];
    [engine showOriginalOfPath:fileAlias];
    PASS([[shower shown] count] == 1 &&
             [[[shower shown] lastObject] isEqual:(@[ @[ @"report.txt" ], root ])],
         "the original is selected in a window of its folder");
    PASS([GWStubAsked() count] == 0, "with no alert");
    [engine showOriginalOfPath:lostAlias];
    PASS([[shower shown] count] == 1 && [GWStubAsked() count] == 1 &&
             [[[GWStubAsked() lastObject] objectForKey:@"title"]
                 isEqual:@"The original of \u201Clost alias.txt\u201D could not be found."],
         "an alias without an original shows the alert and nothing else");
    engine.host = nil;
  }
  END_SET("S-ALIAS-205 Show Original")

  START_SET("S-ALIAS-201 Make Alias groups by folder")
  {
    GWOperations *engine = [GWOperations sharedOperations];
    NSString *other = [folder stringByAppendingPathComponent:@"inner.txt"];

    [GWStubStartedRequests() removeAllObjects];
    [engine makeAliasesOfPaths:@[ file, plain, other ] then:nil];
    PASS([GWStubStartedRequests() count] == 2, "one request per folder of the selection");
    {
      GWOperationRequest *request = [GWStubStartedRequests() objectAtIndex:0];

      PASS(request.kind == GWOperationKindAlias && [request.destination isEqual:root] &&
               [request.names isEqual:(@[ @"report.txt", @"plain.txt" ])],
           "the aliases are made beside their originals");
    }
    [GWStubStartedRequests() removeAllObjects];
    [engine makeAliasesOfPaths:@[] then:nil];
    PASS([GWStubStartedRequests() count] == 0, "nothing selected, nothing started");
  }
  END_SET("S-ALIAS-201 Make Alias groups by folder")

  [fm removeItemAtPath:root error:NULL];
  START_SET("S-ALIAS-206 the arrow is a small grey-framed tile in the lower left corner")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSBitmapImageRep *arrow = GWBitmapByDrawing(NSMakeSize(48, 48), ^{
    GWDrawLinkArrow(NSMakeRect(0, 0, 48, 48));
  });
  NSInteger maxX = 0, minY = 48;
  for (NSInteger x = 0; x < 48; x++) {
    for (NSInteger y = 0; y < 48; y++) {
      if ([[arrow colorAtX:x y:y] alphaComponent] > 0.5) {
        maxX = MAX(maxX, x);
        minY = MIN(minY, y);
      }
    }
  }
  PASS(maxX == 14 && minY == 33, "it covers the lower left 14 points of a 48 point icon (%d %d)",
       (int)maxX, (int)minY);
  NSColor *edge = [[arrow colorAtX:maxX y:40] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  PASS(fabs([edge redComponent] - 0.4) < 0.05, "its frame is grey, not black (%g)",
       (double)[edge redComponent]);
  END_SET("S-ALIAS-206 the arrow is a small grey-framed tile in the lower left corner")

  [pool release];
  return 0;
}
