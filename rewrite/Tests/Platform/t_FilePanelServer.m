/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The file panel service (S-PLAT-710 to S-PLAT-716): the request and reply
 * shapes, the server name, and the server itself, called over Distributed
 * Objects by client processes (this program started again with --client),
 * as the toolkit modules call it.  The panels are a stand-in presenter
 * that answers when the test says so. */

#import "GWFilePanelServer.h"
#import "Testing.h"

@interface Presenter : NSObject <GWFilePanelPresenter>
@property (nonatomic, retain) NSMutableArray *shown;
@property (nonatomic, retain) NSMutableArray *dismissed;
@property (nonatomic, retain) NSMutableDictionary *finishers;
- (void)answer:(NSString *)identifier with:(NSDictionary *)reply;
@end

@implementation Presenter
- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _shown = [[NSMutableArray alloc] init];
    _dismissed = [[NSMutableArray alloc] init];
    _finishers = [[NSMutableDictionary alloc] init];
  }
  return self;
}
- (void)presentFilePanel:(NSDictionary *)request finish:(void (^)(NSDictionary *))finish
{
  PASS([NSThread isMainThread], "the presenter is asked on the main thread");
  [_shown addObject:request];
  [_finishers setObject:[[finish copy] autorelease] forKey:[request objectForKey:@"RequestID"]];
}
- (void)dismissFilePanel:(NSString *)identifier
{
  [_dismissed addObject:identifier];
  [self answer:identifier with:nil];
}
- (void)answer:(NSString *)identifier with:(NSDictionary *)reply
{
  void (^finish)(NSDictionary *) = [_finishers objectForKey:identifier];
  if (finish != nil) {
    finish(reply);
    [_finishers removeObjectForKey:identifier];
  }
}
@end

static void RunUntil(NSTimeInterval seconds, BOOL (^done)(void))
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];

  while (!done() && [limit timeIntervalSinceNow] > 0) {
    @autoreleasepool {
      [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                               beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
  }
}

/* The client: --client name request-plist prints the reply as a property
 * list; --cancel name id sends the one-way cancel. */
static int Client(NSArray *arguments)
{
  NSString *name = [arguments objectAtIndex:2];
  id proxy = [NSConnection rootProxyForConnectionWithRegisteredName:name host:nil];

  if (proxy == nil) {
    printf("no server\n");
    return 1;
  }
  [proxy setProtocolForProxy:@protocol(GWFilePanelServer)];
  if ([[arguments objectAtIndex:1] isEqual:@"--cancel"]) {
    [proxy cancelFilePanel:[arguments objectAtIndex:3]];
    return 0;
  }
  /* Old style property lists have no numbers. */
  NSMutableDictionary *request = [[[arguments objectAtIndex:3] propertyList] mutableCopy];
  for (NSString *key in @[ @"PID", @"ParentWindow", @"CurrentFilter" ]) {
    if ([request objectForKey:key] != nil) {
      [request setObject:@([[request objectForKey:key] longLongValue]) forKey:key];
    }
  }
  NSDictionary *reply = [proxy runFilePanel:[request autorelease]];
  printf("%s\n", [[reply description] UTF8String]);
  return 0;
}

/* A client process with its output pipe. */
static NSTask *StartClient(NSArray *arguments, NSPipe **output)
{
  NSTask *task = [[[NSTask alloc] init] autorelease];
  NSPipe *pipe = [NSPipe pipe];

  [task setLaunchPath:[[NSBundle mainBundle] executablePath]];
  [task setArguments:arguments];
  [task setStandardOutput:pipe];
  [task launch];
  *output = pipe;
  return task;
}

static NSDictionary *Reply(NSTask *task, NSPipe *pipe)
{
  NSData *data;
  NSString *text;

  RunUntil(10, ^BOOL {
    return ![task isRunning];
  });
  if ([task isRunning]) {
    return nil;
  }
  data = [[pipe fileHandleForReading] readDataToEndOfFile];
  text = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
  NS_DURING
  {
    NSDictionary *reply = [text propertyList];
    NS_VALUERETURN(reply, NSDictionary *);
  }
  NS_HANDLER
  {
    NSLog(@"not a reply: %@", text);
  }
  NS_ENDHANDLER
  return nil;
}

int main(int argc, char **argv)
{
  @autoreleasepool {
    NSArray *arguments = [[NSProcessInfo processInfo] arguments];

    if ([arguments count] > 2 && ([[arguments objectAtIndex:1] isEqual:@"--client"] ||
                                  [[arguments objectAtIndex:1] isEqual:@"--cancel"])) {
      return Client(arguments);
    }

    START_SET("requests (S-PLAT-711)")
    NSDictionary *request;
    PASS(GWFilePanelNormalizedRequest(@{ @"Mode" : @"Open" }) == nil, "a request needs its id");
    PASS(GWFilePanelNormalizedRequest(@{ @"RequestID" : @"1-1", @"Mode" : @"Print" }) == nil,
         "and a known mode");
    PASS(GWFilePanelNormalizedRequest(@"Open") == nil, "and must be a dictionary");
    request = GWFilePanelNormalizedRequest(@{
      @"RequestID" : @"1-2",
      @"Mode" : @"Save",
      @"Title" : @"Export",
      @"Prompt" : @42,
      @"Folder" : @"relative/folder",
      @"File" : @"/tmp/a.txt",
      @"AllowsMultiple" : @"yes",
      @"ParentWindow" : @(0x2a00007),
      @"Filters" : @[
        @{@"Name" : @"Text",
          @"Patterns" : @[ @"*.txt" ]},
        @"junk",
        @{@"Name" : @"PNG",
          @"MIMETypes" : @[ @"image/png" ],
          @"Patterns" : @[ @3 ]}
      ],
      @"CurrentFilter" : @1,
      @"Choices" : @[
        @{
          @"ID" : @"enc",
          @"Label" : @"Encoding",
          @"Options" : @[ @{ @"ID" : @"utf8" }, @{} ],
          @"Default" : @"utf8"
        },
        @{ @"ID" : @"bom" }, @{ @"Label" : @"no id" }
      ]
    });
    PASS([[request objectForKey:@"Title"] isEqual:@"Export"] &&
             [request objectForKey:@"Prompt"] == nil &&
             [request objectForKey:@"AllowsMultiple"] == nil,
         "keys of the wrong type are left out");
    PASS([request objectForKey:@"Folder"] == nil &&
             [[request objectForKey:@"File"] isEqual:@"/tmp/a.txt"],
         "paths must be absolute");
    PASS([[request objectForKey:@"ConfirmOverwrite"] boolValue],
         "Save confirms an overwrite unless told otherwise");
    PASS([[request objectForKey:@"ParentWindow"] unsignedLongValue] == 0x2a00007,
         "the parent window is kept");
    PASS(([[request objectForKey:@"Filters"]
             isEqual:(@[
               @{@"Name" : @"Text",
                 @"Patterns" : @[ @"*.txt" ],
                 @"MIMETypes" : @[]},
               @{@"Name" : @"PNG",
                 @"Patterns" : @[],
                 @"MIMETypes" : @[ @"image/png" ]}
             ])]),
         "filters are complete and malformed ones dropped");
    PASS([[request objectForKey:@"CurrentFilter"] intValue] == 1, "the current filter is kept");
    PASS(([[request objectForKey:@"Choices"]
             isEqual:(@[
               @{
                 @"ID" : @"enc",
                 @"Label" : @"Encoding",
                 @"Options" : @[ @{ @"ID" : @"utf8", @"Label" : @"utf8" } ],
                 @"Default" : @"utf8"
               },
               @{ @"ID" : @"bom", @"Label" : @"bom" }
             ])]),
         "choices with options or as checkboxes, those without an id dropped");
    request = GWFilePanelNormalizedRequest(@{
      @"RequestID" : @"1-3",
      @"Mode" : @"Open",
      @"Filters" : @[ @{ @"Name" : @"All" } ],
      @"CurrentFilter" : @4
    });
    PASS([request objectForKey:@"CurrentFilter"] == nil &&
             [request objectForKey:@"ConfirmOverwrite"] == nil,
         "a filter index out of range is dropped; Open has no overwrite question");
    END_SET("requests (S-PLAT-711)")

    START_SET("replies (S-PLAT-712)")
    PASS(([GWFilePanelNormalizedReply(nil) isEqual:@{ @"Result" : @"Cancel" }]), "nothing: Cancel");
    PASS(([GWFilePanelNormalizedReply(
             @{@"Result" : @"OK",
               @"Paths" : @[ @"rel" ]}) isEqual:@{ @"Result" : @"Cancel" }]),
         "OK without an absolute path is a Cancel");
    PASS(([GWFilePanelNormalizedReply(@{
           @"Result" : @"OK",
           @"Paths" : @[ @"/a", @7 ],
           @"CurrentFilter" : @0,
           @"Choices" : @{ @"bom" : @"true" }
         }) isEqual:(@{
              @"Result" : @"OK",
              @"Paths" : @[ @"/a" ],
              @"CurrentFilter" : @0,
              @"Choices" : @{ @"bom" : @"true" }
            })]),
         "OK carries the paths, the filter and the choices");
    END_SET("replies (S-PLAT-712)")

    START_SET("filters (S-PLAT-716)")
    NSDictionary *table = GWMIMEExtensionsFromText(@"# comment\n"
                                                    "text/plain\ttxt text  # plain\n"
                                                    "image/png png\n"
                                                    "image/JPEG jpg jpeg\n"
                                                    "application/x-empty\n"
                                                    "text/plain conf\n");
    NSArray *resolved;
    PASS(([[table objectForKey:@"text/plain"] isEqual:(@[ @"txt", @"text", @"conf" ])]) &&
             [table objectForKey:@"application/x-empty"] == nil,
         "mime.types lines give each type its extensions");
    resolved = GWFilePanelResolvedFilters(@[
      @{
        @"Name" : @"Text",
        @"Patterns" : @[ @"*.txt", @"README" ],
        @"MIMETypes" : @[ @"text/plain" ]
      },
      @{@"Name" : @"Images",
        @"Patterns" : @[],
        @"MIMETypes" : @[ @"image/*" ]},
      @{@"Name" : @"Odd",
        @"Patterns" : @[],
        @"MIMETypes" : @[ @"x/unknown" ]}
    ],
                                          table);
    PASS(([[[resolved objectAtIndex:0] objectForKey:@"Patterns"]
             isEqual:(@[ @"*.txt", @"README", @"*.text", @"*.conf" ])]),
         "a MIME type adds the patterns of its extensions, each once");
    PASS([[[resolved objectAtIndex:1] objectForKey:@"Patterns"] containsObject:@"*.png"] &&
             [[[resolved objectAtIndex:1] objectForKey:@"Patterns"] containsObject:@"*.jpeg"],
         "type/* takes every type of the family");
    PASS([[[resolved objectAtIndex:2] objectForKey:@"Patterns"] count] == 0 &&
             GWFilePanelNameMatchesFilter(@"anything", [resolved objectAtIndex:2]),
         "an unknown type leaves a filter that shows everything");
    {
      NSDictionary *filter =
          @{@"Patterns" : @[ @"*.txt", @"Makefile*", @"img?.[pj]ng", @"[!.]*.c" ]};
      PASS(GWFilePanelNameMatchesFilter(@"notes.txt", filter) &&
               GWFilePanelNameMatchesFilter(@"NOTES.TXT", filter),
           "globs match, letter case ignored");
      PASS(GWFilePanelNameMatchesFilter(@"Makefile.am", filter) &&
               GWFilePanelNameMatchesFilter(@"img1.png", filter) &&
               GWFilePanelNameMatchesFilter(@"img2.jng", filter) &&
               !GWFilePanelNameMatchesFilter(@"img10.png", filter),
           "* ? and [...] as in the shell");
      PASS(GWFilePanelNameMatchesFilter(@"main.c", filter) &&
               !GWFilePanelNameMatchesFilter(@".hidden.c", filter) &&
               !GWFilePanelNameMatchesFilter(@"notes.txt.bak", filter),
           "a negated set, and the whole name must match");
    }
    END_SET("filters (S-PLAT-716)")

    START_SET("the server name (S-PLAT-710)")
    PASS([GWFilePanelServerNameIn(@{}) isEqual:@"io.github.gershwin-desktop.FilePanelServer"],
         "the name the toolkit modules ask for");
    PASS([GWFilePanelServerNameIn(@{ @"GAD_FILEPANEL_SERVER_NAME" : @"T" }) isEqual:@"T"] &&
             [GWFilePanelServerNameIn(@{ @"GAD_FILEPANEL_SERVER_NAME" : @"" })
                 isEqual:GWFilePanelServerName],
         "GAD_FILEPANEL_SERVER_NAME names another server");
    END_SET("the server name (S-PLAT-710)")

    START_SET("the server (S-PLAT-710, S-PLAT-713 to S-PLAT-715)")
    {
      NSString *name = [NSString stringWithFormat:@"GWFilePanelTest%d", getpid()];
      Presenter *presenter = [[[Presenter alloc] init] autorelease];
      GWFilePanelServer *server =
          [[[GWFilePanelServer alloc] initWithPresenter:presenter] autorelease];
      GWFilePanelServer *second =
          [[[GWFilePanelServer alloc] initWithPresenter:presenter] autorelease];
      NSPipe *pipeA, *pipeB, *pipeC, *pipeD;
      NSTask *taskA, *taskB, *taskC, *taskD;
      NSDictionary *replyA, *replyB;

      PASS([server vendWithName:name], "the server is vended");
      PASS(![second vendWithName:name], "a second server finds the name taken and yields");

      taskA =
          StartClient(@[ @"--client", name, @"{RequestID = a; Mode = Open; Title = A;}" ], &pipeA);
      taskB = StartClient(@[ @"--client", name, @"{RequestID = b; Mode = Save; Name = x.txt;}" ],
                          &pipeB);
      RunUntil(10, ^BOOL {
        return [[presenter shown] count] == 2;
      });
      PASS([[presenter shown] count] == 2, "two programs get a panel each at the same time");
      PASS([[[presenter shown] valueForKey:@"Title"] containsObject:@"A"] &&
               [[[presenter shown] valueForKey:@"ConfirmOverwrite"] containsObject:@YES],
           "the presenter gets the normalized requests");

      /* The later panel is answered first: its program must not wait for
       * the earlier one. */
      [presenter answer:@"b" with:@{@"Result" : @"OK", @"Paths" : @[ @"/tmp/x.txt" ]}];
      replyB = Reply(taskB, pipeB);
      PASS(([replyB isEqual:(
                                @{@"Result" : @"OK",
                                  @"Paths" : @[ @"/tmp/x.txt" ]})]),
           "a panel answered first returns at once while another is still up");
      PASS([taskA isRunning], "and the other program still waits for its panel");

      taskC = StartClient(@[ @"--cancel", name, @"a" ], &pipeC);
      replyA = Reply(taskA, pipeA);
      PASS([[presenter dismissed] containsObject:@"a"] &&
               [replyA isEqual:@{ @"Result" : @"Cancel" }],
           "cancelFilePanel: closes the panel and the caller gets Cancel");
      Reply(taskC, pipeC);

      taskD = StartClient(@[ @"--client", name, @"{RequestID = d; Mode = Print;}" ], &pipeD);
      PASS(([Reply(taskD, pipeD) isEqual:@{ @"Result" : @"Cancel" }]) &&
               [[presenter shown] count] == 2,
           "a malformed request gets Cancel without a panel");

      {
        /* A program that ends while its panel is up. */
        NSTask *gone = [[[NSTask alloc] init] autorelease];
        NSString *plist;
        [gone setLaunchPath:@"/bin/sleep"];
        [gone setArguments:@[ @"0.5" ]];
        [gone launch];
        plist = [NSString stringWithFormat:@"{RequestID = e; Mode = ChooseFolder; PID = %d;}",
                                           [gone processIdentifier]];
        taskD = StartClient(@[ @"--client", name, plist ], &pipeD);
        [gone waitUntilExit];
        PASS(([Reply(taskD, pipeD) isEqual:@{ @"Result" : @"Cancel" }]) &&
                 [[presenter dismissed] containsObject:@"e"],
             "the panel of a program that ended is closed");
      }

      taskA = StartClient(@[ @"--client", name, @"{RequestID = f; Mode = Open;}" ], &pipeA);
      RunUntil(10, ^BOOL {
        return [[presenter finishers] objectForKey:@"f"] != nil;
      });
      [server stop];
      PASS(([Reply(taskA, pipeA) isEqual:@{ @"Result" : @"Cancel" }]),
           "a request still waiting when the server stops gets Cancel");
    }
    END_SET("the server (S-PLAT-710, S-PLAT-713 to S-PLAT-715)")
  }
  return 0;
}
