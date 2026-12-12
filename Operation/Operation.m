/* Operation.m
 *  
 * Copyright (C) 2004-2015 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: March 2004
 *
 * This file is part of the GNUstep Workspace application
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 * 
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 * 
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GNUstepBase/GNUstep.h>

#import "Operation.h"
#import "FileOpInfo.h"
#import "Functions.h"
#import "FSNAlias.h"
#import "FSNFunctions.h"


@implementation Operation

/* An operation asks before it starts when its "<operation>Confirm" default
 * is NO. Only the ones that cannot be undone from the Trash ask unless the
 * user says otherwise: a copy or a move the user just dragged needs no
 * second thought. */
+ (void)initialize
{
  if (self == [Operation class])
    {
      NSArray *quiet = [NSArray arrayWithObjects: NSWorkspaceMoveOperation,
                                NSWorkspaceCopyOperation,
                                NSWorkspaceLinkOperation,
                                NSWorkspaceDuplicateOperation,
                                FSNWorkspaceCreateAliasOperation,
                                NSWorkspaceRecycleOperation,
                                @"WorkspaceRecycleOutOperation", nil];
      NSMutableDictionary *defaults = [NSMutableDictionary dictionary];
      NSUInteger i;

      for (i = 0; i < [quiet count]; i++)
        {
          [defaults setObject: [NSNumber numberWithBool: YES]
                       forKey: [[quiet objectAtIndex: i] stringByAppendingString: @"Confirm"]];
        }
      [[NSUserDefaults standardUserDefaults] registerDefaults: defaults];
    }
}

- (void)dealloc
{
  RELEASE (fileOperations);
    
  [super dealloc];
}

- (id)init
{
  self = [super init];
  
  if (self) {  
    fileOperations = [NSMutableArray new];
    fopRef = 0;
    fm = [NSFileManager defaultManager];
    nc = [NSNotificationCenter defaultCenter];
  }
  
  return self;
}

- (void)setFilenamesCut:(BOOL)value
{
  filenamesCut = value;
}

- (BOOL)filenamesWasCut
{
  return filenamesCut;
}

+ (NSString *)refusalForOperation:(NSString *)operation
                           source:(NSString *)source
                      destination:(NSString *)destination
                            files:(NSArray *)files
{
  NSString *dst;
  NSString *base;
  NSUInteger i;

  if (([operation isEqual: NSWorkspaceMoveOperation]
       || [operation isEqual: NSWorkspaceCopyOperation]
       || [operation isEqual: NSWorkspaceLinkOperation]
       || [operation isEqual: @"WorkspaceRecycleOutOperation"]) == NO)
    {
      return nil;
    }

  /* Compared where the files really are: a link to a folder inside the
   * item leads into the item all the same.  The items themselves are not
   * resolved, a link is copied or moved as the link. */
  dst = [destination stringByResolvingSymlinksInPath];
  base = [source stringByResolvingSymlinksInPath];
  if ([dst isEqual: base])
    {
      return NSLocalizedString(@"The items are already in this folder.", @"");
    }
  for (i = 0; i < [files count]; i++)
    {
      NSString *item = [base stringByAppendingPathComponent: [files objectAtIndex: i]];

      if ([dst isEqual: item] || isSubpathOfPath (item, dst))
        {
          return [NSString stringWithFormat:
            NSLocalizedString(@"\"%@\" cannot be put into itself.", @""),
            [files objectAtIndex: i]];
        }
    }
  return nil;
}

- (void)performOperation:(NSDictionary *)opdict
{
  NSString *operation = [opdict objectForKey: @"operation"];
  NSString *source = [opdict objectForKey: @"source"];
  NSString *destination = [opdict objectForKey: @"destination"];
  NSArray *files = [opdict objectForKey: @"files"];
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSString *confirmString = [operation stringByAppendingString: @"Confirm"];
  BOOL confirm = !([defaults boolForKey: confirmString]);
  BOOL usewin = ![defaults boolForKey: @"fopstatusnotshown"];
  NSString *opbase;
  NSArray *opfiles;
  NSMutableArray *oppaths;
  NSMutableArray *filesInfo;
  int action;
  FileOpInfo *info;
  NSUInteger i;

  /* Allow an operation to override the defaults-based confirmation with an
   * explicit value (e.g. "confirm" = NO when a more specific dialog such as
   * AppDataTrash has already asked the user). */
  id confirmOverride = [opdict objectForKey: @"confirm"];
  if (confirmOverride != nil)
    confirm = [confirmOverride boolValue];

  if (files == nil)
    {
      files = [NSArray arrayWithObject: @""];
    }

  opfiles = files;

  {
    NSString *refusal = [Operation refusalForOperation: operation
                                                source: source
                                           destination: destination
                                                 files: files];

    if (refusal != nil)
      {
        NSRunAlertPanel(nil, @"%@", NSLocalizedString(@"OK", @""), nil, nil, refusal);
        return;
      }
  }

  if ([operation isEqual: @"WorkspaceRenameOperation"]
      || [operation isEqual: @"WorkspaceCreateDirOperation"]
      || [operation isEqual: @"WorkspaceCreateFileOperation"])
    {    
      confirm = NO;
      usewin = NO;
    }
   
  if ([operation isEqual: NSWorkspaceMoveOperation]
      || [operation isEqual: NSWorkspaceCopyOperation]
      || [operation isEqual: NSWorkspaceLinkOperation]
      || [operation isEqual: NSWorkspaceDuplicateOperation]
      || [operation isEqual: FSNWorkspaceCreateAliasOperation]
      || [operation isEqual: NSWorkspaceRecycleOperation]
      || [operation isEqual: NSWorkspaceDestroyOperation]
      || [operation isEqual: @"WorkspaceRecycleOutOperation"])
    {
      opbase = source;
    }
  else
    {
      opbase = destination;
    }

  if ([operation isEqual: @"WorkspaceRenameOperation"])
    {
      opfiles = [NSArray arrayWithObject: [source lastPathComponent]];
      opbase = [source stringByDeletingLastPathComponent];
    }
  
  action = MOVE;
  if ([operation isEqual: NSWorkspaceMoveOperation]
      || [operation isEqual: NSWorkspaceRecycleOperation]
      || [operation isEqual: @"WorkspaceRecycleOutOperation"])
    {    
      action = MOVE;
    } else if ([operation isEqual: NSWorkspaceDestroyOperation] 
	       || [operation isEqual: @"WorkspaceemptyTrashOperation"])
    {
      action = DESTROY;
    } else if ([operation isEqual: NSWorkspaceCopyOperation]
	       || [operation isEqual: NSWorkspaceLinkOperation]
	       || [operation isEqual: NSWorkspaceDuplicateOperation]
	       || [operation isEqual: FSNWorkspaceCreateAliasOperation])
    {
      action = COPY;
    } else if ([operation isEqual: @"WorkspaceRenameOperation"])
    {
      action = RENAME;
    } else if ([operation isEqual: @"WorkspaceCreateDirOperation"] 
	       || [operation isEqual: @"WorkspaceCreateFileOperation"])
    {
      action = CREATE;
    }

  if ([self verifyFileAtPath: opbase forOperation: nil] == NO)
    {
      return;
    }

  oppaths = [NSMutableArray array];
  filesInfo = [NSMutableArray array];

  for (i = 0; i < [opfiles count]; i++)
    {
      NSString *opfile = [opfiles objectAtIndex: i];
      NSString *oppath = [opbase stringByAppendingPathComponent: opfile];

      if ([self verifyFileAtPath: oppath forOperation: operation])
	{
	  NSDictionary *attributes = [fm fileAttributesAtPath: oppath traverseLink: NO];
	  NSData *date = [attributes objectForKey: NSFileModificationDate];
	  NSDictionary *dict = [NSDictionary dictionaryWithObjectsAndKeys: opfile, @"name", date, @"date", nil]; 
          
	  [oppaths addObject: oppath];
	  [filesInfo addObject: dict];
	} else
	{
	  return;
	}
    }
  
  for (i = 0; i < [oppaths count]; i++)
    {
      NSString *oppath = [oppaths objectAtIndex: i];

      if ([self isLockedAction: action onPath: oppath])
	{
	  NSRunAlertPanel(nil, 
			  NSLocalizedString(@"Some files are in use by another operation!", @""),
			  NSLocalizedString(@"OK", @""), 
			  nil, 
			  nil);  
	  return;
	}
    }
  
  info = [FileOpInfo operationOfType: operation
                                 ref: [self fileOpRef]
                              source: source
                         destination: destination
                               files: filesInfo
                        confirmation: confirm
                           usewindow: usewin
                          controller: self];
  [info setUndoRole: [opdict objectForKey: GWFileUndoRoleKey]];
  
  [fileOperations insertObject: info atIndex: [fileOperations count]];
  [info startOperation];
}

- (BOOL)isLockedAction:(int)action
                onPath:(NSString *)path 
{
  NSUInteger i;
  
  for (i = 0; i < [fileOperations count]; i++) {
    FileOpInfo *info = [fileOperations objectAtIndex: i];
    
    if ([self isLockedByOperation: info action: action onPath: path]) {
      return YES;
    }
  }
  
  return NO;
}

- (BOOL)isLockedByOperation:(FileOpInfo *)opinfo
                     action:(int)action
                     onPath:(NSString *)path 
{
  NSString *optype = [opinfo type];
  NSString *opsrc = [opinfo source];
  NSString *opdst = [opinfo destination];
  NSArray *opfiles = [opinfo files];
  NSMutableArray *opsrcpaths = [NSMutableArray array];
  NSMutableArray *opdstpaths = [NSMutableArray array];
  NSUInteger i;

  if ([optype isEqual: NSWorkspaceDuplicateOperation] == NO) {
    for (i = 0; i < [opfiles count]; i++) {
      NSDictionary *fdict = [opfiles objectAtIndex: i];
      NSString *opfile = [fdict objectForKey: @"name"];

      [opsrcpaths addObject: [opsrc stringByAppendingPathComponent: opfile]];
      [opdstpaths addObject: [opdst stringByAppendingPathComponent: opfile]];
    }
  
  } else {
    NSArray *dupfiles = [opinfo dupfiles];
  
    for (i = 0; i < [opfiles count]; i++) {
      NSDictionary *fdict = [opfiles objectAtIndex: i];
      NSString *opfile = [fdict objectForKey: @"name"];

      [opsrcpaths addObject: [opsrc stringByAppendingPathComponent: opfile]];
    }

    for (i = 0; i < [dupfiles count]; i++) {
      NSString *dupfile = [dupfiles objectAtIndex: i];

      [opdstpaths addObject: [opdst stringByAppendingPathComponent: dupfile]];
    }
  }
    
  if (action == CREATE) {    
    path = [path stringByDeletingLastPathComponent];
  }

  if ([optype isEqual: NSWorkspaceMoveOperation]
                    || [optype isEqual: NSWorkspaceRecycleOperation]
                    || [optype isEqual: @"WorkspaceRecycleOutOperation"]) {
    //
    // source
    //
    if ([opsrcpaths containsObject: path]
            || [self descendentOfPath: path inPaths: opsrcpaths]
                  || [self ascendentOfPath: path inPaths: opsrcpaths]) {
      return YES;
    }
     
    //             
    // destination
    //
    if ((action == MOVE) || (action == RENAME) 
                              || (action == DESTROY) || (action == CREATE)) {
      if ([self descendentOfPath: path inPaths: opdstpaths]) {
        return YES;
      }
    }
    if ([opdstpaths containsObject: path]) {  
      return YES;
    }
    if ([self ascendentOfPath: path inPaths: opdstpaths]) {
      return YES;
    }
  }

  if ([optype isEqual: NSWorkspaceCopyOperation]
                  || [optype isEqual: NSWorkspaceLinkOperation]
                  || [optype isEqual: NSWorkspaceDuplicateOperation]) {
    //
    // source
    //    
    if ((action == MOVE) || (action == RENAME) 
                              || (action == DESTROY) || (action == CREATE)) {
      if ([opsrcpaths containsObject: path]
              || [self descendentOfPath: path inPaths: opsrcpaths]
                    || [self ascendentOfPath: path inPaths: opsrcpaths]) {
        return YES;
      } 
    }

    //             
    // destination
    //
    if ((action == MOVE) || (action == RENAME) 
	|| (action == DESTROY) || (action == CREATE)) {
      if ([self descendentOfPath: path inPaths: opdstpaths]) {
        return YES;
      }
    }
    if ([opdstpaths containsObject: path]) {  
      return YES;
    }
    if ([self ascendentOfPath: path inPaths: opdstpaths]) {
      return YES;
    }
  }

  if ([optype isEqual: NSWorkspaceDestroyOperation]
            || [optype isEqual: @"WorkspaceemptyTrashOperation"]) {
    //             
    // destination
    //
    if ([opdstpaths containsObject: path]
            || [self descendentOfPath: path inPaths: opdstpaths]
                  || [self ascendentOfPath: path inPaths: opdstpaths]) {
      return YES;
    }
  }

  return NO;
}

- (void)endOfFileOperation:(FileOpInfo *)op
{
  [fileOperations removeObject: op];
}

- (FileOpInfo *)fileOpWithRef:(NSUInteger)ref
{
  NSUInteger i;
  
  for (i = 0; i < [fileOperations count]; i++) {
    FileOpInfo *op = [fileOperations objectAtIndex: i];
  
    if ([op ref] == ref) {
      return op;
    }
  }

  return nil;
}

- (NSUInteger)fileOpRef
{
  return fopRef++;
}

- (BOOL)verifyFileAtPath:(NSString *)path
            forOperation:(NSString *)operation
{
  NSString *chpath = path;
  BOOL valid;
  BOOL isDir;
  
  if (operation && ([operation isEqual: @"WorkspaceCreateDirOperation"]
                  || [operation isEqual: @"WorkspaceCreateFileOperation"]))
    {    
      chpath = [path stringByDeletingLastPathComponent];
    }
  
  valid = [fm fileExistsAtPath: chpath isDirectory:&isDir];
  
  if (valid == NO)
    {
    /* case of broken symlink */
    valid = ([fm fileAttributesAtPath: chpath traverseLink: NO] != nil);
  }
  
  if (valid == NO)
    {
      NSString *err = NSLocalizedString(@"Error", @"");
      NSString *msg = NSLocalizedString(@": no such file or directory!", @"");
      NSString *buttstr = NSLocalizedString(@"Continue", @"");
      NSMutableDictionary *notifObj = [NSMutableDictionary dictionaryWithCapacity: 1];		
      NSString *basePath = [chpath stringByDeletingLastPathComponent];
      
      NSRunAlertPanel(err, [NSString stringWithFormat: @"%@%@", chpath, msg], buttstr, nil, nil);   
      
      [notifObj setObject: NSWorkspaceDestroyOperation forKey: @"operation"];	
      [notifObj setObject: basePath forKey: @"source"];	
      [notifObj setObject: basePath forKey: @"destination"];	
      [notifObj setObject: [NSArray arrayWithObject: [chpath lastPathComponent]] 
                   forKey: @"files"];	
      
      [[NSDistributedNotificationCenter defaultCenter]
 				postNotificationName: @"GWFileSystemWillChangeNotification"
                                              object: nil userInfo: notifObj];
      
      [[NSDistributedNotificationCenter defaultCenter]
 				postNotificationName: @"GWFileSystemDidChangeNotification"
                                              object: nil userInfo: notifObj];
      
      return NO;
    }
  else
    {
      if ([operation isEqual: NSWorkspaceMoveOperation]
          || [operation isEqual: NSWorkspaceRecycleOperation]
          || [operation isEqual: NSWorkspaceDestroyOperation] 
          || [operation isEqual: @"WorkspaceRecycleOutOperation"]
          || [operation isEqual: @"WorkspaceRenameOperation"])
        {
          if (isDir)
            {
              NSArray *specialPathArray;
              NSString *fullPath;
              BOOL protected = NO;

              NSString *err = NSLocalizedString(@"Error", @"");
              NSString *msg = NSLocalizedString(@": Directory Protected!", @"");
              NSString *buttstr = NSLocalizedString(@"Continue", @"");	
      
              
              fullPath = [path stringByExpandingTildeInPath];
              specialPathArray = NSSearchPathForDirectoriesInDomains(NSApplicationDirectory, NSAllDomainsMask, YES);
              if ([specialPathArray indexOfObject:fullPath] != NSNotFound)
                protected = YES;

              if (!protected)
                {
                  specialPathArray = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSAllDomainsMask, YES);
                  if ([specialPathArray indexOfObject:fullPath] != NSNotFound)
                    protected = YES;
                }

              if (!protected)
                {
                  specialPathArray = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSAllDomainsMask, YES);
                  if ([specialPathArray indexOfObject:fullPath] != NSNotFound)
                    protected = YES;
                }

              if (!protected)
                {
                  specialPathArray = NSSearchPathForDirectoriesInDomains(NSDesktopDirectory, NSAllDomainsMask, YES);
                  if ([specialPathArray indexOfObject:fullPath] != NSNotFound)
                    protected = YES;
                }

              if (protected)
                {
                  NSRunAlertPanel(err, [NSString stringWithFormat: @"%@%@", path, msg], buttstr, nil, nil);
                  return NO;
                }
            }        
        }
    }
  
  return YES;
}

- (BOOL)ascendentOfPath:(NSString *)path 
                inPaths:(NSArray *)paths
{
  NSUInteger i;

  for (i = 0; i < [paths count]; i++) {  
    if (isSubpath([paths objectAtIndex: i], path)) {
      return YES;
    }
  }

  return NO;
}

- (BOOL)descendentOfPath:(NSString *)path 
                 inPaths:(NSArray *)paths
{
  NSUInteger i;

  for (i = 0; i < [paths count]; i++) {  
    if (isSubpath(path, [paths objectAtIndex: i])) {
      return YES;
    }
  }

  return NO;
}

- (BOOL)operationsPending
{
  return ([fileOperations count] > 0);
}

@end
