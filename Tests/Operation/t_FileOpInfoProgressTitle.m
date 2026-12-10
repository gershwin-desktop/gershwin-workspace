/* t_FileOpInfoProgressTitle.m - the title of a file operation's progress
 * row: one whole sentence for each operation and case, in every language
 * with the same placeholders as the English one.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "FSNAlias.h"
#import "FileOpInfo.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

static NSString *title(NSString *op, NSUInteger done, NSUInteger total, NSString *name)
{
  return [FileOpInfo progressTitleForOperation:op
                                     itemsDone:done
                                    itemsTotal:total
                                      itemName:name
                                   destination:@"/home/user/Documents"];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSArray *ops = @[
    NSWorkspaceCopyOperation, NSWorkspaceMoveOperation, NSWorkspaceRecycleOperation,
    @"WorkspaceRecycleOutOperation", NSWorkspaceDuplicateOperation, NSWorkspaceLinkOperation,
    FSNWorkspaceCreateAliasOperation, NSWorkspaceDestroyOperation, @"WorkspaceemptyTrashOperation"
  ];
  NSString *op;

  PASS_EQUAL(title(NSWorkspaceCopyOperation, 0, 0, nil), @"Preparing to copy...",
             "while the items are counted the title says so");
  PASS_EQUAL(title(NSWorkspaceCopyOperation, 1, 1, @"Report.pdf"),
             @"Copying “Report.pdf” to “Documents”", "a single item is named");
  PASS_EQUAL(title(NSWorkspaceCopyOperation, 12, 340, nil),
             @"Copying 12 of 340 items to “Documents”", "several items are counted");
  PASS_EQUAL(title(NSWorkspaceRecycleOperation, 2, 3, nil), @"Moving 2 of 3 items to the Trash",
             "the Trash is named as such");
  PASS_EQUAL(title(NSWorkspaceDestroyOperation, 1, 1, @"Old"), @"Deleting “Old”",
             "a deletion has no destination");

  [FileOpInfo
      setStringsBundle:
          [NSBundle
              bundleWithPath:[[[NSFileManager defaultManager] currentDirectoryPath]
                                 stringByAppendingPathComponent:@"../../Workspace/Resources"]]];
  [NSUserDefaults setUserLanguages:@[ @"German" ]];
  [[FileOpInfo stringsBundle] setValue:nil forKey:@"_localizations"];
  PASS_EQUAL(title(NSWorkspaceCopyOperation, 12, 340, nil),
             @"12 von 340 Objekten werden nach „Documents“ kopiert", "German has its own sentence");
  for (op in ops) {
    NSString *counted = title(op, 7, 9, nil);
    NSString *single = title(op, 1, 1, @"ITEM");

    PASS([counted rangeOfString:@"7"].location != NSNotFound &&
             [counted rangeOfString:@"9"].location != NSNotFound,
         "German keeps the counts (%s)", [op UTF8String]);
    PASS([op isEqual:@"WorkspaceemptyTrashOperation"] ||
             [single rangeOfString:@"ITEM"].location != NSNotFound,
         "German keeps the item name (%s)", [op UTF8String]);
    PASS([title(op, 0, 0, nil) length] > 0, "German says what it prepares (%s)", [op UTF8String]);
  }

  [arp release];
  return 0;
}
