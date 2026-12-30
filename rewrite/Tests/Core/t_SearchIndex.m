/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The index side of a search (S-SRCH-210): which searches the index
 * answers, what it is asked, and that an index that cannot answer is an
 * error and never an empty result.  A script stands in for the index's
 * query tool, so the user's own index is not needed. */

#import "CoreTestSupport.h"
#import "GWSearchCriteria.h"
#import "GWSearchIndex.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static GWSearchSpec *Spec(NSString *scope, NSString *text, GWSearchMatch match, NSArray *rows)
{
  GWSearchSpec *spec = [[GWSearchSpec alloc] init];
  spec.scope = scope;
  spec.text = text;
  spec.match = match;
  spec.rows = rows;
  return spec;
}

static GWSearchRow *R(NSString *criterion, NSString *op, id value)
{
  return [GWSearchRow rowWithCriterion:criterion operator:op value:value];
}

static NSString *WriteScript(NSString *path, NSString *body)
{
  [[@"#!/bin/sh\n" stringByAppendingString:body] writeToFile:path
                                                  atomically:NO
                                                    encoding:NSUTF8StringEncoding
                                                       error:NULL];
  [[NSFileManager defaultManager] setAttributes:@{
    NSFilePosixPermissions : @0755
  }
                                   ofItemAtPath:path
                                          error:NULL];
  return path;
}

/* The names found, sorted; nil when the index did not answer. */
static NSArray *Search(GWSearchIndex *index, GWSearchSpec *spec, NSError **error)
{
  NSMutableArray *found = [NSMutableArray array];
  BOOL answered = [index searchWithSpec:spec
                                   date:[NSDate date]
                                handler:^BOOL(NSString *path) {
                                  [found addObject:[path lastPathComponent]];
                                  return YES;
                                }
                                  error:error];
  return answered ? [found sortedArrayUsingSelector:@selector(compare:)] : nil;
}

/* The helper as built, or nil. */
static NSString *SearchToolPath(void)
{
  for (NSString *path in @[ @"../../Workspace/obj/searchtool", @"../Workspace/obj/searchtool" ]) {
    if ([[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
      return [path stringByStandardizingPath];
    }
  }
  return nil;
}

/* What the helper writes for spec when folder is the indexed one. */
static NSString *RunSearchTool(NSString *tool, GWSearchSpec *spec, NSString *folder, int *status)
{
  NSTask *task = [[NSTask alloc] init];
  NSPipe *input = [NSPipe pipe], *output = [NSPipe pipe];
  NSString *tree = [[[NSFileManager defaultManager] currentDirectoryPath]
      stringByAppendingPathComponent:@"../.."];
  NSMutableDictionary *environment = [[[NSProcessInfo processInfo] environment] mutableCopy];
  /* The libraries of the tree before installed ones, and after them those
   * this test found the same way, such as GNUstep's where no loader
   * configuration names them. */
  NSString *libraries = [NSString stringWithFormat:@"%@/Core/GWCore.framework/Versions/1:"
                                                   @"%@/CoreServices/GWCoreServices.framework/"
                                                   @"Versions/1",
                                                   tree, tree];
  NSString *inherited = [environment objectForKey:@"LD_LIBRARY_PATH"];
  if ([inherited length] > 0) {
    libraries = [NSString stringWithFormat:@"%@:%@", libraries, inherited];
  }
  [environment setObject:libraries forKey:@"LD_LIBRARY_PATH"];
  [task setEnvironment:environment];
  [task setLaunchPath:tool];
  [task setArguments:@[
    @"-GSMetadataIndexingEnabled", @"YES", @"-GSMetadataIndexablePaths",
    [NSString stringWithFormat:@"(\"%@\")", folder], @"-GSMetadataExcludedPaths", @"()"
  ]];
  [task setStandardInput:input];
  [task setStandardOutput:output];
  [task launch];
  NSMutableData *query =
      [[NSPropertyListSerialization dataWithPropertyList:[spec propertyList]
                                                  format:NSPropertyListXMLFormat_v1_0
                                                 options:0
                                                   error:NULL] mutableCopy];
  [query appendBytes:"" length:1];
  [[input fileHandleForWriting] writeData:query];
  NSData *answer = [[output fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  *status = [task terminationStatus];
  return [[NSString alloc] initWithData:answer encoding:NSUTF8StringEncoding];
}

int main(void)
{
  @autoreleasepool {
    START_SET("S-SRCH-210 what the index answers")
    GWSearchIndex *index = [[GWSearchIndex alloc] initWithFolders:@[ @"/home/u", @"/data" ]
                                                  excludedFolders:@[ @"/home/u/Skip" ]
                                                             tool:@"/bin/true"];
    PASS([index coversFolder:@"/home/u"] && [index coversFolder:@"/home/u/a/b"],
         "an indexed folder and what is inside it are covered")
    PASS(![index coversFolder:@"/home/u2"] && ![index coversFolder:@"/home"],
         "a folder that only begins alike, or holds an indexed one, is not")
    PASS(![index coversFolder:@"/home/u/Skip"] && ![index coversFolder:@"/home/u/Skip/x"],
         "an excluded folder is not covered")
    PASS(![index coversFolder:@"/home/u/.cache/x"], "a hidden folder is not covered")
    PASS([index answersSpec:Spec(GWSearchScopeComputer, @"x", GWSearchMatchName, @[])],
         "the index answers a search of the computer")
    PASS(![index answersSpec:Spec(@"/usr", @"x", GWSearchMatchName, @[])],
         "it does not answer for a folder outside it")
    END_SET("S-SRCH-210 what the index answers")

    START_SET("S-SRCH-210 what the index is asked")
    PASS_EQUAL([GWSearchIndex queryForSpec:Spec(@"/data", @"alph", GWSearchMatchName, @[])],
               @"GSMDItemFSName == \"*alph*\"c", "a name")
    PASS_EQUAL(
        [GWSearchIndex queryForSpec:Spec(@"/data", @"", GWSearchMatchName,
                                         @[ R(GWSearchName, GWSearchStartsWith, @"a\"(b) 'c%") ])],
        @"GSMDItemFSName == \"a*b*c**\"c",
        "characters the query language uses cannot leave the value")
    PASS_EQUAL([GWSearchIndex
                   queryForSpec:Spec(@"/data", @"over the lazy-dogs", GWSearchMatchContents, @[])],
               @"GSMDItemTextContent == \"*over*\"c && GSMDItemTextContent == \"*lazy*\"c && "
               @"GSMDItemTextContent == \"*dogs*\"c",
               "contents word by word, without words too short to be indexed")
    PASS([GWSearchIndex queryForSpec:Spec(@"/data", @"2026", GWSearchMatchContents, @[])] == nil,
         "a text without a word cannot be asked for")
    PASS_EQUAL([GWSearchIndex queryForSpec:Spec(@"/data", @"", GWSearchMatchName,
                                                @[ R(GWSearchKind, GWSearchIs, @"folder") ])],
               @"GSMDItemFSName == \"*\"c", "other criteria are tested on every indexed path")
    END_SET("S-SRCH-210 what the index is asked")

    START_SET("S-SRCH-210 the index's answer")
    NSString *root = MakeTempFolder();
    NSString *docs = [root stringByAppendingPathComponent:@"docs"];
    MakeFolder(root, @"docs");
    MakeFolder(docs, @"alpha");
    WriteFile(docs, @"alpha.txt", 1);
    WriteFile(docs, @"Gr\u00fc\u00dfe alpha.txt", 1);
    WriteFile(docs, @"unlisted alpha.txt", 1);
    WriteFile(docs, @"beta.txt", 1);
    WriteFile(docs, @"._alpha.txt", 1);
    WriteFile(root, @"alpha outside.txt", 1);
    NSString *asked = [root stringByAppendingPathComponent:@"asked"];
    /* A sleeping child holds the output open, as a daemon the tool started
     * would. */
    NSString *tool = WriteScript(
        [root stringByAppendingPathComponent:@"tool"],
        [NSString stringWithFormat:
                      @"printf '%%s\\n' \"$@\" > '%@'\nsleep 20 &\n"
                      @"for n in '' /alpha /alpha.txt '/Gr\u00fc\u00dfe alpha.txt' /beta.txt "
                      @"/._alpha.txt /gone-alpha.txt '/../alpha outside.txt'; do\n"
                      @"  printf '%%s\\n' \"%@$n\"\ndone\n",
                      asked, docs]);
    GWSearchIndex *index = [[GWSearchIndex alloc] initWithFolders:@[ root ]
                                                  excludedFolders:nil
                                                             tool:tool];
    NSDate *began = [NSDate date];
    NSArray *names = Search(index, Spec(docs, @"ALPHA", GWSearchMatchName, @[]), NULL);
    NSArray *want = @[ @"Gr\u00fc\u00dfe alpha.txt", @"alpha", @"alpha.txt" ];
    PASS([[NSSet setWithArray:names] containsObject:@"alpha.txt"] &&
             ![names containsObject:@"unlisted alpha.txt"],
         "only paths of the index are found; the folder is not read")
    PASS([[NSSet setWithArray:want] isSubsetOfSet:[NSSet setWithArray:names]] &&
             ![names containsObject:@"beta.txt"] && ![names containsObject:@"._alpha.txt"] &&
             ![names containsObject:@"gone-alpha.txt"] && ![names containsObject:@"docs"],
         "each is tested again: other names, metadata files, files that are gone and the "
         "searched folder itself are left out")
    PASS(-[began timeIntervalSinceNow] < 5.0,
         "the search ends with the tool, though a process it started holds the output open")
    NSString *want2 =
        [NSString stringWithFormat:@"-onlyin\n%@\nGSMDItemFSName == \"*ALPHA*\"c\n", docs];
    PASS_EQUAL([NSString stringWithContentsOfFile:asked encoding:NSUTF8StringEncoding error:NULL],
               want2, "the tool is asked for the folder only")
    names = Search(index,
                   Spec(docs, @"", GWSearchMatchName, @[ R(GWSearchKind, GWSearchIs, @"folder") ]),
                   NULL);
    PASS_EQUAL(names, @[ @"alpha" ], "a criterion the index does not hold is tested on the file")
    names = Search(index, Spec(docs, @"zebra", GWSearchMatchContents, @[]), NULL);
    PASS([names containsObject:@"beta.txt"],
         "the contents are the index's to judge, the file is not read")
    END_SET("S-SRCH-210 the index's answer")

    START_SET("S-SRCH-210 an index that cannot answer")
    NSString *root = MakeTempFolder();
    WriteFile(root, @"alpha.txt", 1);
    GWSearchSpec *spec = Spec(root, @"alpha", GWSearchMatchName, @[]);
    NSError *error = nil;
    NSString *failing = WriteScript([root stringByAppendingPathComponent:@"failing"], @"exit 1\n");
    GWSearchIndex *index = [[GWSearchIndex alloc] initWithFolders:@[ root ]
                                                  excludedFolders:nil
                                                             tool:failing];
    PASS(Search(index, spec, &error) == nil && [[error localizedDescription] length] > 0,
         "a tool that fails is an error")
    error = nil;
    index = [[GWSearchIndex alloc] initWithFolders:@[ root ] excludedFolders:nil tool:nil];
    PASS(Search(index, spec, &error) == nil && error != nil, "so is a missing tool")
    error = nil;
    index = [[GWSearchIndex alloc] initWithFolders:nil excludedFolders:nil tool:@"/bin/true"];
    PASS(Search(index, Spec(GWSearchScopeComputer, @"alpha", GWSearchMatchName, @[]), &error) ==
                 nil &&
             error != nil,
         "and a search of the computer when nothing is indexed")
    RemoveFolder(root);
    END_SET("S-SRCH-210 an index that cannot answer")

    START_SET("S-SRCH-210 the helper asks the index")
    NSString *tool = SearchToolPath();
    if (tool == nil) {
      SKIP("the search helper is not built")
    }
    NSString *root = MakeTempFolder();
    NSString *other = MakeTempFolder();
    WriteFile(root, @"gwunindexed.txt", 1);
    WriteFile(other, @"gwunindexed.txt", 1);
    int status = 0;
    /* No index knows the new file, so only a walk could find it. */
    NSString *answer =
        RunSearchTool(tool, Spec(root, @"gwunindexed", GWSearchMatchName, @[]), root, &status);
    PASS([answer hasPrefix:@"searchtool-ready"] &&
             [answer rangeOfString:@"gwunindexed.txt"].location == NSNotFound,
         "a folder the index covers is not walked")
    answer =
        RunSearchTool(tool, Spec(other, @"gwunindexed", GWSearchMatchName, @[]), root, &status);
    PASS([answer rangeOfString:@"gwunindexed.txt"].location != NSNotFound && status == 0,
         "a folder outside the index is walked")
    answer = RunSearchTool(tool, Spec(root, @"2026", GWSearchMatchContents, @[]), root, &status);
    PASS([answer hasPrefix:@"searchtool-ready"] && status == 1,
         "a search the index cannot answer ends with a failure and no result")
    RemoveFolder(root);
    RemoveFolder(other);
    END_SET("S-SRCH-210 the helper asks the index")
  }
  return 0;
}
