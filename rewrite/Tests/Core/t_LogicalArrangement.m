/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Arrange Logically, computed without a display (S-VIEW-052 to S-VIEW-066). */

#import "CoreTestSupport.h"
#import "GWLogicalArrangement.h"
#import "Testing.h"

static NSPoint Place(GWLogicalArrangement *arrangement, NSString *name)
{
  NSValue *value = [arrangement.places objectForKey:name];
  return value == nil ? NSMakePoint(-1, -1) : [value pointValue];
}

static BOOL At(GWLogicalArrangement *arrangement, NSString *name, CGFloat x, CGFloat y)
{
  NSPoint p = Place(arrangement, name);
  return fabs(p.x - x) < 0.01 && fabs(p.y - y) < 0.01;
}

int main(void)
{
  @autoreleasepool {
    START_SET("roles")
    PASS(GWLogicalRoleOfName(@"README.md", NO) == GWLogicalRoleEntryPoint,
         "a README is an entry point")
    PASS(GWLogicalRoleOfName(@"readme.de.md", NO) == GWLogicalRoleEntryPoint,
         "so is a translated README")
    PASS(GWLogicalRoleOfName(@"index.html", NO) == GWLogicalRoleEntryPoint, "and index.html")
    PASS(GWLogicalRoleOfName(@"install.sh", NO) == GWLogicalRoleEntryPoint, "and install.sh")
    PASS(GWLogicalRoleOfName(@"Install-Linux.txt", NO) == GWLogicalRoleEntryPoint,
         "and a stem starting with install-")
    PASS(GWLogicalRoleOfName(@"LICENSE", NO) == GWLogicalRoleProjectMetadata, "LICENSE is metadata")
    PASS(GWLogicalRoleOfName(@"ChangeLog", NO) == GWLogicalRoleEntryNote, "ChangeLog is a note")
    PASS(GWLogicalRoleOfName(@"GNUmakefile", NO) == GWLogicalRoleMainArtifact,
         "a GNUmakefile is the main artifact")
    PASS(GWLogicalRoleOfName(@"Makefile", NO) == GWLogicalRoleBuild, "a Makefile is build")
    PASS(GWLogicalRoleOfName(@"rules.mk", NO) == GWLogicalRoleBuild, "so is a .mk file")
    PASS(GWLogicalRoleOfName(@"build-all.sh", NO) == GWLogicalRoleBuild, "and build*.sh")
    PASS(GWLogicalRoleOfName(@"run.sh", NO) == GWLogicalRoleSource, "another script is source")
    PASS(GWLogicalRoleOfName(@".editorconfig", NO) == GWLogicalRoleProjectMetadata,
         ".editorconfig is metadata")
    PASS(GWLogicalRoleOfName(@".gitignore", NO) == GWLogicalRoleInfrastructure,
         "another dot file is infrastructure")
    PASS(GWLogicalRoleOfName(@"main.m", NO) == GWLogicalRoleSource, "main.m is source")
    PASS(GWLogicalRoleOfName(@"guide.pdf", NO) == GWLogicalRoleDocumentation,
         "a PDF is documentation")
    PASS(GWLogicalRoleOfName(@"parser_test", NO) == GWLogicalRoleTest, "_test is a test")
    PASS(GWLogicalRoleOfName(@"api.spec", NO) == GWLogicalRoleTest, ".spec is a test")
    PASS(GWLogicalRoleOfName(@"logo.PNG", NO) == GWLogicalRoleAsset, "a picture is an asset")
    PASS(GWLogicalRoleOfName(@"disk.dmg", NO) == GWLogicalRoleMainArtifact,
         "a disk image is a product")
    PASS(GWLogicalRoleOfName(@"data.xyz", NO) == GWLogicalRoleUnknown, "anything else is unknown")
    PASS(GWLogicalRoleOfName(@"Viewer.app", YES) == GWLogicalRoleMainArtifact,
         "S-VIEW-053 an application bundle is the main artifact, not a plain folder")
    PASS(GWLogicalRoleOfName(@".cache", YES) == GWLogicalRoleInfrastructure,
         "S-VIEW-053 any dot folder is infrastructure")
    PASS(GWLogicalRoleOfName(@"Sources", YES) == GWLogicalRoleSource, "Sources is source")
    PASS(GWLogicalRoleOfName(@"docs", YES) == GWLogicalRoleDocumentation, "docs is documentation")
    PASS(GWLogicalRoleOfName(@"Examples", YES) == GWLogicalRoleExample, "Examples are examples")
    PASS(GWLogicalRoleOfName(@"tests", YES) == GWLogicalRoleTest, "tests are tests")
    PASS(GWLogicalRoleOfName(@"icons", YES) == GWLogicalRoleAsset, "icons are assets")
    PASS(GWLogicalRoleOfName(@"scripts", YES) == GWLogicalRoleUtility, "scripts are utilities")
    PASS(GWLogicalRoleOfName(@"stuff", YES) == GWLogicalRoleContainer, "any other folder contains")
    PASS(GWLogicalImportance(GWLogicalRoleInfrastructure) == 0.15 &&
             GWLogicalImportance(GWLogicalRoleContainer) == 0.55,
         "S-VIEW-055 importance")
    END_SET("roles")

    START_SET("grid and bands")
    /* Without a font each name is 8 points a character plus 24 wide. */
    NSArray *names = @[
      @"README.txt", @"TODO", @"examples", @"proj.c", @"Makefile", @"src", @"LICENSE", @".git",
      @"README.md"
    ];
    NSSet *folders = [NSSet setWithObjects:@"examples", @"src", @".git", nil];
    GWLogicalArrangement *a = [[GWLogicalArrangement alloc] initWithNames:names
                                                                  folders:folders
                                                            inFolderNamed:@"proj"
                                                                 iconSize:48
                                                                    width:500
                                                                nameWidth:nil];
    PASS_EQUAL(a.entryPoint, @"README.md", "S-VIEW-056 README.md wins over README.txt")
    PASS([a.places count] == [names count], "every item is placed")
    PASS(At(a, @"README.md", 250, 52), "S-VIEW-059 the entry point is centered on the top row")
    PASS(At(a, @"TODO", 250, 128), "S-VIEW-058 the notes follow")
    PASS(At(a, @"examples", 250, 204), "then the examples")
    PASS(At(a, @"proj.c", 250, 356), "S-VIEW-057 the main artifact after one empty row")
    PASS(At(a, @"README.txt", 250, 432), "S-VIEW-061 a wide file alone in its row")
    PASS(At(a, @"Makefile", 250, 508), "the next wide file in the next row")
    PASS(At(a, @"LICENSE", 250, 584), "a narrow file does not join folders")
    PASS(At(a, @"src", 158, 660) && At(a, @".git", 342, 660),
         "S-VIEW-062 two folders leave the center column empty, the more important first")

    GWLogicalArrangement *again = [[GWLogicalArrangement alloc] initWithNames:names
                                                                      folders:folders
                                                                inFolderNamed:@"proj"
                                                                     iconSize:48
                                                                        width:500
                                                                    nameWidth:nil];
    PASS_EQUAL(again.places, a.places, "S-VIEW-063 the same items give the same places")

    GWLogicalArrangement *wide = [[GWLogicalArrangement alloc] initWithNames:@[ @"README" ]
                                                                     folders:[NSSet set]
                                                               inFolderNamed:@"x"
                                                                    iconSize:48
                                                                       width:600
                                                                   nameWidth:nil];
    PASS(At(wide, @"README", 300, 52), "S-VIEW-059 an even column count is made odd, centered");

    GWLogicalArrangement *odd = [[GWLogicalArrangement alloc] initWithNames:@[ @"README" ]
                                                                    folders:[NSSet set]
                                                              inFolderNamed:@"x"
                                                                   iconSize:48
                                                                      width:501
                                                                  nameWidth:nil];
    PASS(At(odd, @"README", 250, 52), "S-VIEW-064 whole points, truncated toward zero");

    GWLogicalNameWidth narrow = ^CGFloat(NSString *name) {
      return 10;
    };
    GWLogicalArrangement *tool =
        [[GWLogicalArrangement alloc] initWithNames:@[ @"main.m", @"GNUmakefile", @"README" ]
                                            folders:[NSSet set]
                                      inFolderNamed:@"tool"
                                           iconSize:48
                                              width:500
                                          nameWidth:narrow];
    PASS(At(tool, @"README", 250, 52) && At(tool, @"GNUmakefile", 250, 204) &&
             At(tool, @"main.m", 250, 280),
         "S-VIEW-054 a GNUmakefile takes the main row")
    PASS_EQUAL(tool.buildMains, @[ @"GNUmakefile" ],
               "S-VIEW-065 the GNUmakefile is named for its label")

    GWLogicalArrangement *plain =
        [[GWLogicalArrangement alloc] initWithNames:@[ @"b.c", @"a.c", @"notes.txt" ]
                                            folders:[NSSet set]
                                      inFolderNamed:@"x"
                                           iconSize:48
                                              width:500
                                          nameWidth:narrow];
    PASS(a.entryPoint != nil && plain.entryPoint == nil, "no entry point without one")
    PASS(At(plain, @"b.c", 250, 52), "S-VIEW-057 without a main artifact the first source leads")
    PASS(At(plain, @"a.c", 158, 128) && At(plain, @"notes.txt", 342, 128),
         "S-VIEW-058 no empty row when no band was used")

    GWLogicalArrangement *app = [[GWLogicalArrangement alloc]
        initWithNames:@[ @"lib", @"Viewer.app" ]
              folders:[NSSet setWithObjects:@"lib", @"Viewer.app", nil]
        inFolderNamed:@"x"
             iconSize:48
                width:500
            nameWidth:narrow];
    PASS(At(app, @"Viewer.app", 250, 52) && At(app, @"lib", 250, 128),
         "S-VIEW-053 an application leads")

    GWLogicalNameWidth huge = ^CGFloat(NSString *name) {
      return 2000;
    };
    GWLogicalArrangement *longName = [[GWLogicalArrangement alloc] initWithNames:@[ @"a.c", @"b.c" ]
                                                                         folders:[NSSet set]
                                                                   inFolderNamed:@"x"
                                                                        iconSize:48
                                                                           width:500
                                                                       nameWidth:huge];
    PASS(At(longName, @"a.c", 250, 52) && At(longName, @"b.c", 250, 128),
         "S-VIEW-060 a name wider than the grid takes every column, one per row")
    END_SET("grid and bands")

    START_SET("S-VIEW-052 name terms, S-VIEW-056 one entry point, S-VIEW-062 placing a row")
    PASS(GWLogicalRoleOfName(@"Setup.EXE", NO) == GWLogicalRoleMainArtifact,
         "S-VIEW-052 the extension is compared in lower case")
    PASS(GWLogicalRoleOfName(@".app", NO) == GWLogicalRoleInfrastructure,
         "S-VIEW-052 a name whose only dot is its first has no extension")
    PASS(GWLogicalRoleOfName(@"SRC", YES) == GWLogicalRoleSource,
         "S-VIEW-052 a folder name is compared in lower case")
    PASS(GWLogicalRoleOfName(@"README", NO) == GWLogicalRoleEntryPoint &&
             GWLogicalRoleOfName(@"readme.final.txt", NO) == GWLogicalRoleEntryPoint,
         "S-VIEW-052 the stem is the name without its last extension")
    GWLogicalNameWidth narrow = ^CGFloat(NSString *name) {
      return 10;
    };
    NSSet *none = [NSSet set];
    GWLogicalArrangement *r = [[GWLogicalArrangement alloc] initWithNames:@[ @"README.txt", @"README" ]
                                                                  folders:none
                                                            inFolderNamed:@"x"
                                                                 iconSize:48
                                                                    width:500
                                                                nameWidth:narrow];
    PASS_EQUAL(r.entryPoint, @"README", "S-VIEW-056 no extension (0.9) beats txt (0.8)")
    r = [[GWLogicalArrangement alloc] initWithNames:@[ @"README.de", @"index.html" ]
                                            folders:none
                                      inFolderNamed:@"x"
                                           iconSize:48
                                              width:500
                                          nameWidth:narrow];
    PASS_EQUAL(r.entryPoint, @"index.html", "S-VIEW-056 readme.de ranks 0.0, index 0.7")
    r = [[GWLogicalArrangement alloc] initWithNames:@[ @"about.html", @"start.html" ]
                                            folders:none
                                      inFolderNamed:@"x"
                                           iconSize:48
                                              width:500
                                          nameWidth:narrow];
    PASS_EQUAL(r.entryPoint, @"start.html", "S-VIEW-056 start 0.7 beats about 0.5")
    r = [[GWLogicalArrangement alloc] initWithNames:@[ @"readme.md", @"README.md" ]
                                            folders:none
                                      inFolderNamed:@"x"
                                           iconSize:48
                                              width:500
                                          nameWidth:narrow];
    PASS_EQUAL(r.entryPoint, @"README.md", "S-VIEW-056 ties go to the name that sorts first by character code")
    r = [[GWLogicalArrangement alloc] initWithNames:@[ @"README.md", @"README.txt" ]
                                            folders:none
                                      inFolderNamed:@"x"
                                           iconSize:48
                                              width:500
                                          nameWidth:narrow];
    PASS(At(r, @"README.md", 250, 52) && At(r, @"README.txt", 250, 204),
         "S-VIEW-056 the other entry point becomes documentation, below the empty row")
    r = [[GWLogicalArrangement alloc] initWithNames:@[ @"a.dat", @"b.dat", @"c.dat" ]
                                            folders:none
                                      inFolderNamed:@"x"
                                           iconSize:48
                                              width:500
                                          nameWidth:narrow];
    PASS(At(r, @"a.dat", 158, 52) && At(r, @"b.dat", 250, 52) && At(r, @"c.dat", 342, 52),
         "S-VIEW-062 an odd row takes adjacent columns around the center one")
    r = [[GWLogicalArrangement alloc] initWithNames:@[ @"a.dat", @"b.dat", @"c.dat", @"d.dat" ]
                                            folders:none
                                      inFolderNamed:@"x"
                                           iconSize:48
                                              width:500
                                          nameWidth:narrow];
    PASS(At(r, @"a.dat", 66, 52) && At(r, @"b.dat", 158, 52) && At(r, @"c.dat", 342, 52) &&
             At(r, @"d.dat", 434, 52),
         "S-VIEW-062 an even row leaves the center column empty")
    r = [[GWLogicalArrangement alloc] initWithNames:@[ @"a.dat", @"b.dat", @"c.dat", @"d.dat", @"e.dat", @"f.dat" ]
                                            folders:none
                                      inFolderNamed:@"x"
                                           iconSize:48
                                              width:500
                                          nameWidth:narrow];
    PASS(At(r, @"e.dat", 434, 52) && At(r, @"f.dat", 250, 128),
         "S-VIEW-061 a row takes items while (items + 1) times its span fits the columns")
    END_SET("S-VIEW-052 name terms, S-VIEW-056 one entry point, S-VIEW-062 placing a row")

    START_SET("source checkouts")
    NSString *root = MakeTempFolder();
    PASS(![GWLogicalArrangement isSourceCheckout:root], "a plain folder is no checkout")
    WriteFile(root, @".git", 10);
    PASS(![GWLogicalArrangement isSourceCheckout:root], "S-VIEW-066 a .git file does not count")
    RemoveFolder([root stringByAppendingPathComponent:@".git"]);
    [[NSFileManager defaultManager]
              createDirectoryAtPath:[root stringByAppendingPathComponent:@".git"]
        withIntermediateDirectories:NO
                         attributes:nil
                              error:NULL];
    PASS([GWLogicalArrangement isSourceCheckout:root], "a .git directory does")
    RemoveFolder(root);
    END_SET("source checkouts")
  }
  return 0;
}
