/* MDIndexing.m
 *  
 * Copyright (C) 2006-2013 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: February 2006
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

#import <AppKit/AppKit.h>
#include <unistd.h>
#import "MDIndexing.h"
#import "CategoriesEditor.h"
#import "StartAppWin.h"

#import "FSNFunctions.h"
#import "MDIndexingRules.h"


@implementation MDIndexing

- (void)dealloc
{
  if (statusTimer && [statusTimer isValid]) {
    [statusTimer invalidate];
  }
  DESTROY (statusTimer);

  TEST_RELEASE (indexedPaths);
  TEST_RELEASE (excludedPaths);
  TEST_RELEASE (excludedSuffixes);
  TEST_RELEASE (startAppWin);  
  TEST_RELEASE (indexedStatusPath);
  TEST_RELEASE (indexedStatusLock);
  TEST_RELEASE (statusWindow);
  TEST_RELEASE (errorLogPath);
  TEST_RELEASE (errorWindow);
  
  [super dealloc];
}

- (void)mainViewDidLoad
{
  if (loaded == NO) {
    id cell;
    CGFloat fonth;
    int index;
    NSString *str;
    
    fm = [NSFileManager defaultManager];
    nc = [NSNotificationCenter defaultCenter];
    dnc = [NSDistributedNotificationCenter defaultCenter];

    index = [tabView indexOfTabViewItemWithIdentifier: @"paths"];
    [[tabView tabViewItemAtIndex: index] setLabel: NSLocalizedString(@"Paths", @"")];

    index = [tabView indexOfTabViewItemWithIdentifier: @"results"];
    [[tabView tabViewItemAtIndex: index] setLabel: NSLocalizedString(@"Search Results", @"")];

    [indexedScroll setBorderType: NSBezelBorder];
    [indexedScroll setHasHorizontalScroller: YES];
    [indexedScroll setHasVerticalScroller: YES]; 

    cell = [NSBrowserCell new];
    fonth = [[cell font] defaultLineHeightForFont];

    indexedMatrix = [[NSMatrix alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)
                                               mode: NSRadioModeMatrix 
                                          prototype: cell
                                       numberOfRows: 0 
                                    numberOfColumns: 0];
    RELEASE (cell);                     
    [indexedMatrix setIntercellSpacing: NSZeroSize];
    [indexedMatrix setCellSize: NSMakeSize([indexedScroll contentSize].width, fonth)];
    [indexedMatrix setAutoscroll: YES];
    [indexedMatrix setAllowsEmptySelection: YES];
    [indexedScroll setDocumentView: indexedMatrix];	
    RELEASE (indexedMatrix);
    [indexedMatrix setTarget: self];
    [indexedMatrix setAction: @selector(indexedMatrixAction:)];

    [excludedScroll setBorderType: NSBezelBorder];
    [excludedScroll setHasHorizontalScroller: YES];
    [excludedScroll setHasVerticalScroller: YES]; 

    excludedMatrix = [[NSMatrix alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)
                                                mode: NSRadioModeMatrix 
                                           prototype: [[NSBrowserCell new] autorelease]
                                        numberOfRows: 0 
                                     numberOfColumns: 0];
    [excludedMatrix setIntercellSpacing: NSZeroSize];
    [excludedMatrix setCellSize: NSMakeSize([excludedScroll contentSize].width, fonth)];
    [excludedMatrix setAutoscroll: YES];
	  [excludedMatrix setAllowsEmptySelection: YES];
	  [excludedScroll setDocumentView: excludedMatrix];	
    RELEASE (excludedMatrix);
    [excludedMatrix setTarget: self];
    [excludedMatrix setAction: @selector(excludedMatrixAction:)];

    [suffixScroll setBorderType: NSBezelBorder];
    [suffixScroll setHasHorizontalScroller: YES];
    [suffixScroll setHasVerticalScroller: YES]; 

    suffixMatrix = [[NSMatrix alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)
                                              mode: NSRadioModeMatrix 
                                         prototype: [[NSBrowserCell new] autorelease]
                                      numberOfRows: 0 
                                   numberOfColumns: 0];
    [suffixMatrix setIntercellSpacing: NSZeroSize];
    [suffixMatrix setCellSize: NSMakeSize([suffixScroll contentSize].width, fonth)];
    [suffixMatrix setAutoscroll: YES];
    [suffixMatrix setAllowsEmptySelection: YES];
    [suffixScroll setDocumentView: suffixMatrix];	
    RELEASE (suffixMatrix);
    [suffixMatrix setTarget: self];
    [suffixMatrix setAction: @selector(suffixMatrixAction:)]; 

    [suffixField setStringValue: @""];
    
    pathsUnselReply = NSUnselectNow;
    searchResultsReply = NSUnselectNow;
    loaded = YES;
  
    [revertButton setEnabled: NO];
    [applyButton setEnabled: NO];
        
    [statusWindow setTitle: NSLocalizedString(@"Status", @"")];
    [statusWindow setFrameUsingName: @"mdindexing_status_win"];
    [statusWindow setDelegate: self];

    [statusScroll setBorderType: NSBezelBorder];
    [statusScroll setHasHorizontalScroller: NO];
    [statusScroll setHasVerticalScroller: YES]; 
    statusView = [[NSTextView alloc] initWithFrame: [[statusScroll contentView] bounds]];
    [statusView setEditable: NO];
    [statusView setSelectable: NO];
    [statusView setVerticallyResizable: YES];
    [statusView setHorizontallyResizable: NO];
    [statusView setFont: [NSFont userFixedPitchFontOfSize: 0]];
    [statusScroll setDocumentView: statusView];
    RELEASE (statusView);

    [errorWindow setTitle: NSLocalizedString(@"Error log", @"")];
    [errorWindow setFrameUsingName: @"mdindexing_error_win"];
    [errorWindow setDelegate: self];
    [errorScroll setBorderType: NSBezelBorder];
    [errorScroll setHasHorizontalScroller: NO];
    [errorScroll setHasVerticalScroller: YES]; 

    errorView = [[NSTextView alloc] initWithFrame: [[errorScroll contentView] bounds]];
    [errorView setEditable: NO];
    [errorView setSelectable: NO];
    [errorView setVerticallyResizable: YES];
    [errorView setHorizontallyResizable: YES];
    [errorView setFont: [NSFont userFixedPitchFontOfSize: 0]];
    [errorScroll setDocumentView: errorView];
    RELEASE (errorView);
        
    //
    // Search Results
    //
    str = @"Drag categories to change the order in which results appear.";
    [searchResTitle setStringValue: NSLocalizedString(str, @"")];

    str = @"Only selected categories will appear in search results.";
    [searchResSubtitle setStringValue: NSLocalizedString(str, @"")];
    
    [searchResEditor setMdindexing: self];
    
    [searchResApply setTitle: NSLocalizedString(@"Apply", @"")];
    
    indexedStatusPath = nil;
    errorLogPath = nil;
    statusTimer = nil;
    mdextractor = nil;
  }
}

- (NSPreferencePaneUnselectReply)shouldUnselect
{
  if ((pathsUnselReply == NSUnselectNow) 
                && (searchResultsReply == NSUnselectNow)) {
    return NSUnselectNow;  
  }
    
  return NSUnselectCancel;
}

- (void)willSelect
{
  /* Settings are read here, not in -mainViewDidLoad, because a host may
     load the main view without ever showing it (e.g. to index its labels).
     Later selections keep the lists as they are: -shouldUnselect does not
     let the pane go with unapplied path changes, and an unapplied indexing
     switch must survive together with its enabled Apply button. */
  if (wasSelected == NO) {
    [self showSavedSettings];
  }
}

- (void)didSelect
{
  /* Contacting mdextractor can launch it and wait for it for seconds, and
     the db paths setup creates directories and may raise alerts; none of
     this belongs to a pane that is only loaded and never shown. */
  if (wasSelected == NO) {
    wasSelected = YES;
    [self setupDbPaths];
    [self connectMDExtractor];

  } else if (mdextractor == nil) {
    if (NSRunAlertPanel(nil,
                      NSLocalizedString(@"The mdextractor connection died.\nDo you want to restart it?", @""),
                      NSLocalizedString(@"Yes", @""),
                      NSLocalizedString(@"No", @""),
                      nil)) {
      [self connectMDExtractor];                
    }
  }
}

- (void)willUnselect
{
  if ([statusWindow isVisible]) {
    [statusWindow close];
  }
  if ([errorWindow isVisible]) {
    [errorWindow close];
  }
}

- (void)indexedMatrixAction:(id)sender
{
  [indexedRemove setEnabled: ([[indexedMatrix cells] count] > 0)];  
}

- (IBAction)indexedButtAction:(id)sender
{
  NSPreferencePaneUnselectReply oldReply = pathsUnselReply;
  BOOL changed;

  if (sender == indexedAdd)
    {
      NSString *path;

      /* The open panel must not let the pane be left half edited. */
      pathsUnselReply = NSUnselectCancel;
      path = [self chooseNewPath];
      changed = [self addEntry: path
                       refusal: MDIndexingRefusalToIndex(path, indexedPaths, excludedPaths)
                            to: indexedPaths
                      inMatrix: indexedMatrix];
    }
  else
    {
      changed = [self removeSelectedEntryFrom: indexedPaths inMatrix: indexedMatrix];
    }
  [self listEdited: changed previousReply: oldReply];
}

- (void)excludedMatrixAction:(id)sender
{
  [excludedRemove setEnabled: ([[excludedMatrix cells] count] > 0)];  
}

- (IBAction)excludedButtAction:(id)sender
{
  NSPreferencePaneUnselectReply oldReply = pathsUnselReply;
  BOOL changed;

  if (sender == excludedAdd)
    {
      NSString *path;

      pathsUnselReply = NSUnselectCancel;
      path = [self chooseNewPath];
      changed = [self addEntry: path
                       refusal: MDIndexingRefusalToExclude(path, indexedPaths, excludedPaths)
                            to: excludedPaths
                      inMatrix: excludedMatrix];
    }
  else
    {
      changed = [self removeSelectedEntryFrom: excludedPaths inMatrix: excludedMatrix];
    }
  [self listEdited: changed previousReply: oldReply];
}

- (void)suffixMatrixAction:(id)sender
{
  [suffixRemove setEnabled: ([[suffixMatrix cells] count] > 0)];  
}

- (IBAction)suffixButtAction:(id)sender
{
  NSPreferencePaneUnselectReply oldReply = pathsUnselReply;
  BOOL changed;

  if (sender == suffixAdd)
    {
      NSString *suffix = [suffixField stringValue];

      if ([suffix length] == 0)
        {
          suffix = nil;
        }
      changed = [self addEntry: suffix
                       refusal: MDIndexingRefusalOfSuffix(suffix, excludedSuffixes)
                            to: excludedSuffixes
                      inMatrix: suffixMatrix];
    }
  else
    {
      changed = [self removeSelectedEntryFrom: excludedSuffixes inMatrix: suffixMatrix];
    }
  [suffixField setStringValue: @""];
  [self listEdited: changed previousReply: oldReply];
}

/* Adds entry to entries and as the matrix's last, selected row, unless
 * there is none or a refusal, which is shown. YES when it was added. */
- (BOOL)addEntry:(NSString *)entry
         refusal:(NSString *)refusal
              to:(NSMutableArray *)entries
        inMatrix:(NSMatrix *)matrix
{
  if (entry == nil)
    {
      return NO;
    }
  if (refusal != nil)
    {
      NSRunAlertPanel(nil, @"%@", NSLocalizedString(@"OK", @""), nil, nil, refusal);
      return NO;
    }
  [entries addObject: entry];
  [self appendRowForEntry: entry toMatrix: matrix];
  [self adjustMatrix: matrix];
  [matrix sizeToCells];
  [matrix selectCellAtRow: [[matrix cells] count] - 1 column: 0];
  [matrix sendAction];
  return YES;
}

- (BOOL)removeSelectedEntryFrom:(NSMutableArray *)entries inMatrix:(NSMatrix *)matrix
{
  id cell = [matrix selectedCell];
  NSInteger row, col;

  if (cell == nil)
    {
      return NO;
    }
  [entries removeObject: [cell stringValue]];
  [matrix getRow: &row column: &col ofCell: cell];
  [matrix removeRow: row];
  [self adjustMatrix: matrix];
  [matrix sizeToCells];
  [matrix sendAction];
  return YES;
}

- (void)appendRowForEntry:(NSString *)entry toMatrix:(NSMatrix *)matrix
{
  NSUInteger count = [[matrix cells] count];
  id cell;

  [matrix insertRow: count];
  cell = [matrix cellAtRow: count column: 0];
  [cell setStringValue: entry];
  [cell setLeaf: YES];
}

/* An edit the user may still revert or apply, and the pane may not be
 * left without; one that changed nothing leaves things as they were. */
- (void)listEdited:(BOOL)changed previousReply:(NSPreferencePaneUnselectReply)oldReply
{
  pathsUnselReply = changed ? NSUnselectCancel : oldReply;
  [revertButton setEnabled: (pathsUnselReply != NSUnselectNow)];
  [applyButton setEnabled: (pathsUnselReply != NSUnselectNow)];
}

- (IBAction)enableSwitchAction:(id)sender
{
  BOOL oldEnabled = indexingEnabled;

  indexingEnabled = ([enableSwitch state] == NSOnState);

  [revertButton setEnabled: (oldEnabled != indexingEnabled)];   
  [applyButton setEnabled: (oldEnabled != indexingEnabled)];    
}

- (IBAction)revertButtAction:(id)sender
{
  [self showSavedSettings];
}

- (void)showSavedSettings
{
  DESTROY (indexedPaths);
  DESTROY (excludedPaths);
  DESTROY (excludedSuffixes);

  indexedPaths = [NSMutableArray new];
  excludedPaths = [NSMutableArray new];
  excludedSuffixes = [NSMutableArray new];
  
  [self readDefaults];
  [self showEntries: indexedPaths inMatrix: indexedMatrix removeButton: indexedRemove];
  [self showEntries: excludedPaths inMatrix: excludedMatrix removeButton: excludedRemove];
  [self showEntries: excludedSuffixes inMatrix: suffixMatrix removeButton: suffixRemove];

  pathsUnselReply = NSUnselectNow;
  [revertButton setEnabled: NO];   
  [applyButton setEnabled: NO];
}

- (void)showEntries:(NSArray *)entries
          inMatrix:(NSMatrix *)matrix
      removeButton:(NSButton *)removeButton
{
  NSString *entry;

  if ([matrix numberOfColumns] > 0)
    {
      [matrix removeColumn: 0];
    }
  for (entry in entries)
    {
      [self appendRowForEntry: entry toMatrix: matrix];
    }
  [self adjustMatrix: matrix];
  [matrix sizeToCells];
  [removeButton setEnabled: ([[matrix cells] count] > 0)];
}

- (IBAction)applyButtAction:(id)sender
{
  [self applyChanges];  
  pathsUnselReply = NSUnselectNow; 
  [revertButton setEnabled: NO];   
  [applyButton setEnabled: NO];
}

- (NSString *)chooseNewPath
{
  NSOpenPanel *openPanel = [NSOpenPanel openPanel];
  int result;

  [openPanel setTitle: NSLocalizedString(@"Choose directory", @"")];	
  [openPanel setAllowsMultipleSelection: NO];
  [openPanel setCanChooseFiles: NO];
  [openPanel setCanChooseDirectories: YES];

  result = [openPanel runModalForDirectory: nil file: nil types: nil];
  
  if (result == NSOKButton) {
    return [openPanel filename];
  }
  
  return nil;
}

- (void)adjustMatrix:(NSMatrix *)matrix
{
  NSArray *cells = [matrix cells];
  
  if (cells && [cells count])
    {
      NSSize cellsize = [matrix cellSize];
      CGFloat margin = 10.0;
      CGFloat maxw = margin;
      NSDictionary *fontAttr;
      NSUInteger i;

      fontAttr = [NSDictionary dictionaryWithObject: [[cells objectAtIndex: 0] font] 
                                             forKey: NSFontAttributeName];
                                           
      for (i = 0; i < [cells count]; i++) {
        NSString *str = [[cells objectAtIndex: i] stringValue];
        CGFloat strw = [str sizeWithAttributes: fontAttr].width + margin;
  
        maxw = (strw > maxw) ? strw : maxw;
      }
    
      if (maxw > cellsize.width) {
        [matrix setCellSize: NSMakeSize(maxw, cellsize.height)];
      }
    }
}

- (void)setupDbPaths
{
  NSString *dbdir;
  NSString *lockpath;
  BOOL isdir;
  
  dbdir = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES) lastObject];
  dbdir = [dbdir stringByAppendingPathComponent: @"gmds"];

  if (([fm fileExistsAtPath: dbdir isDirectory: &isdir] &isdir) == NO) {
    if ([fm createDirectoryAtPath: dbdir attributes: nil] == NO) { 
      NSRunAlertPanel(nil, 
                      NSLocalizedString(@"unable to create the db directory.", @""), 
                      NSLocalizedString(@"OK", @""), 
                      nil, 
                      nil); 
      return;
    }
  }

  dbdir = [dbdir stringByAppendingPathComponent: @".db"];

  if (([fm fileExistsAtPath: dbdir isDirectory: &isdir] &isdir) == NO) {
    if ([fm createDirectoryAtPath: dbdir attributes: nil] == NO) { 
      NSRunAlertPanel(nil, 
                      NSLocalizedString(@"unable to create the db directory.", @""), 
                      NSLocalizedString(@"OK", @""), 
                      nil, 
                      nil); 
      return;
    }
  }

  ASSIGN (indexedStatusPath, [dbdir stringByAppendingPathComponent: @"status.plist"]);

  ASSIGN (errorLogPath, [dbdir stringByAppendingPathComponent: @"error.log"]);

  lockpath = [dbdir stringByAppendingPathComponent: @"extractors.lock"];
  indexedStatusLock = [[NSDistributedLock alloc] initWithPath: lockpath];
}

- (void)connectMDExtractor
{
  if (mdextractor == nil) {
    mdextractor = [NSConnection rootProxyForConnectionWithRegisteredName: @"mdextractor" 
                                                                    host: @""];

    if (mdextractor == nil) {
	    NSString *cmd;
      int i;
    
      cmd = [NSTask launchPathForTool: @"mdextractor"];    
                
      /* Its window is only needed when mdextractor has to be launched, so
         loading it with the main view would be wasted work. */
      if (startAppWin == nil) {
        startAppWin = [[StartAppWin alloc] init];
      }
      [startAppWin showWindowWithTitle: @"MDIndexing"
                               appName: @"mdextractor"
                             operation: NSLocalizedString(@"starting:", @"")
                          maxProgValue: 80.0];
    
      [NSTask launchedTaskWithLaunchPath: cmd arguments: nil];
   
      for (i = 1; i <= 80; i++) {
        [startAppWin updateProgressBy: 1.0];
	      [[NSRunLoop currentRunLoop] runUntilDate:
		                     [NSDate dateWithTimeIntervalSinceNow: 0.1]];

        mdextractor = [NSConnection rootProxyForConnectionWithRegisteredName: @"mdextractor" 
                                                                        host: @""];                  
        if (mdextractor) {
          [startAppWin updateProgressBy: 80.0 - i];
          break;
        }
      }

      [[startAppWin win] close];
    }
    
    if (mdextractor) {
      [mdextractor setProtocolForProxy: @protocol(MDExtractorProtocol)];
      RETAIN (mdextractor);
    
	    [[NSNotificationCenter defaultCenter] addObserver: self
	                   selector: @selector(mdextractorConnectionDidDie:)
		                     name: NSConnectionDidDieNotification
		                   object: [mdextractor connectionForProxy]];
    } else {
      NSRunAlertPanel(nil,
              NSLocalizedString(@"unable to contact mdextractor!", @""),
              NSLocalizedString(@"OK", @""),
              nil, 
              nil);  
    }
  }
}

- (void)mdextractorConnectionDidDie:(NSNotification *)notif
{
  id connection = [notif object];

  [nc removeObserver: self
	              name: NSConnectionDidDieNotification
	            object: connection];

  NSAssert(connection == [mdextractor connectionForProxy],
		                                  NSInternalInconsistencyException);
  RELEASE (mdextractor);
  mdextractor = nil;

  if ([self isSelected]) {
    if (NSRunAlertPanel(nil,
                      NSLocalizedString(@"The mdextractor connection died.\nDo you want to restart it?", @""),
                      NSLocalizedString(@"Yes", @""),
                      NSLocalizedString(@"No", @""),
                      nil)) {
      [self connectMDExtractor];                
    }
  }
}

- (IBAction)statusButtAction:(id)sender
{
  if ([statusWindow isVisible] == NO) {
    [statusWindow makeKeyAndOrderFront: nil];
    
    [self readIndexedPathsStatus: nil];
    
    if (statusTimer && [statusTimer isValid]) {
      [statusTimer invalidate];
    }
    DESTROY (statusTimer);

    statusTimer = [NSTimer scheduledTimerWithTimeInterval: 5.0 
						                           target: self 
                                     selector: @selector(readIndexedPathsStatus:) 
																     userInfo: nil 
                                      repeats: YES];
    RETAIN (statusTimer);
  }
}

- (IBAction)errorButtAction:(id)sender
{
  NSString *errstr = @"";

  if ([fm fileExistsAtPath: errorLogPath]) {
	  NS_DURING
	    {
	      errstr = [NSString stringWithContentsOfFile: errorLogPath];
	    }
	  NS_HANDLER
	    {
        errstr = @"";
	    }
	  NS_ENDHANDLER
  }
  
  [errorView setString: errstr];
//  [errorView sizeToFit];

  if ([errorWindow isVisible] == NO) {
    [errorWindow makeKeyAndOrderFront: nil];
  }
}

- (void)readIndexedPathsStatus:(id)sender
{
  CREATE_AUTORELEASE_POOL(arp);

  if (indexedStatusPath && [fm isReadableFileAtPath: indexedStatusPath]) {
    NSArray *status = nil;
    
    if ([indexedStatusLock tryLock] == NO) {
      unsigned sleeps = 0;

      if ([[indexedStatusLock lockDate] timeIntervalSinceNow] < -20.0) {
	      NS_DURING
	        {
	      [indexedStatusLock breakLock];
	        }
	      NS_HANDLER
	        {
	        }
	      NS_ENDHANDLER
      }

      for (sleeps = 0; sleeps < 10; sleeps++) {
	      if ([indexedStatusLock tryLock]) {
	        break;
	      }

        sleeps++;
	      usleep(100000); // 0.1 seconds
	    }

      if (sleeps >= 10) {
        RELEASE (arp);
        return;
	    }
    }

    status = [NSArray arrayWithContentsOfFile: indexedStatusPath];
    [indexedStatusLock unlock];
  
    if (status) {
      NSMutableString *str = [NSMutableString string];
      NSUInteger i;
    
      for (i = 0; i < [status count]; i++) {
        NSDictionary *info = [status objectAtIndex: i];
        NSString *path = [info objectForKey: @"path"];
        BOOL indexed = [[info objectForKey: @"indexed"] boolValue];
        NSNumber *fcount = [info objectForKey: @"count"];
        NSDate *startTime = [info objectForKey: @"start_time"];
        NSDate *endTime = [info objectForKey: @"end_time"];
        NSArray *subPaths = [info objectForKey: @"subpaths"];
                
        [str appendFormat: @"%@\n", path];
        [str appendFormat: @"  indexed: %@\n", (indexed ? @"YES" : @"NO")];
        
        if (startTime) {
          [str appendFormat: @"  start:   %@\n", [startTime description]];
        }
        if (endTime) {
          [str appendFormat: @"  end:     %@\n", [endTime description]];
        }
        if (fcount) {
          [str appendFormat: @"  files:    %lu\n", [fcount unsignedLongValue]];
        }

        if (subPaths && [subPaths count]) {
          unsigned j;
          
          [str appendString: @"  subpaths:\n"];
          
          for (j = 0; j < [subPaths count]; j++) {
            info = [subPaths objectAtIndex: j];
            path = [info objectForKey: @"path"];
            indexed = [[info objectForKey: @"indexed"] boolValue];
            fcount = [info objectForKey: @"count"];
            startTime = [info objectForKey: @"start_time"];
            endTime = [info objectForKey: @"end_time"];
            
            [str appendFormat: @"    %@\n", path];
            [str appendFormat: @"      indexed: %@\n", (indexed ? @"YES" : @"NO")];
            
            if (startTime) {
              [str appendFormat: @"      start:   %@\n", [startTime description]];
            }
            if (endTime) {
              [str appendFormat: @"      end:     %@\n", [endTime description]];
            }
            if (fcount) {
              [str appendFormat: @"      files:    %lu\n", [fcount unsignedLongValue]];
            }          
          }
        }
        
        [str appendString: @"\n"];
      }
  
      [statusView setString: str];
      [statusView sizeToFit];
    }
  }
  
  RELEASE (arp);
}

- (void)windowWillClose:(NSNotification *)aNotification
{
  id win = [aNotification object];
  
  if (win == statusWindow) {
    if (statusTimer && [statusTimer isValid]) {
      [statusTimer invalidate];
    }
    DESTROY (statusTimer);

    [statusWindow saveFrameUsingName: @"mdindexing_status_win"];
  
  } else if (win == errorWindow) {
    [errorWindow saveFrameUsingName: @"mdindexing_error_win"];
  }
}

- (void)readDefaults 
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  id entry;
  
  [defaults synchronize];

  entry = [defaults arrayForKey: @"GSMetadataIndexablePaths"];
  if (entry) {
    [indexedPaths addObjectsFromArray: entry];
    
  } else {
    NSArray *dirs;
    NSUInteger i;
    
    [indexedPaths addObject: NSHomeDirectory()];

    dirs = NSSearchPathForDirectoriesInDomains(NSAllApplicationsDirectory, 
                                                      NSAllDomainsMask, YES);
    [indexedPaths addObjectsFromArray: dirs];

    dirs = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, 
                                                      NSAllDomainsMask, YES);
    for (i = 0; i < [dirs count]; i++) {
      NSString *dir = [dirs objectAtIndex: i];
      NSString *path = [dir stringByAppendingPathComponent: @"Headers"];

      if ([fm fileExistsAtPath: path]) {
        [indexedPaths addObject: path];
      }
      
      path = [dir stringByAppendingPathComponent: @"Documentation"];
      
      if ([fm fileExistsAtPath: path]) {
        [indexedPaths addObject: path];
      }
    }  
  }

  entry = [defaults arrayForKey: @"GSMetadataExcludedPaths"];
  if (entry) {
    [excludedPaths addObjectsFromArray: entry];
  }
  
  entry = [defaults arrayForKey: @"GSMetadataExcludedSuffixes"];
  if (entry == nil) {
    entry = [NSArray arrayWithObjects: @"a", @"d", @"dylib", @"er1", 
                                       @"err", @"extinfo", @"frag", @"la", 
                                       @"log", @"o", @"out", @"part", 
                                       @"sed", @"so", @"status", @"temp",
                                       @"tmp",  
                                       nil];
  } 
  
  [excludedSuffixes addObjectsFromArray: entry];
  
  indexingEnabled = [defaults boolForKey: @"GSMetadataIndexingEnabled"];
  [enableSwitch setState: (indexingEnabled ? NSOnState : NSOffState)];
}

- (void)applyChanges
{
  CREATE_AUTORELEASE_POOL(arp);
  NSUserDefaults *defaults;
  NSMutableDictionary *domain;
  NSMutableDictionary *info;

  defaults = [NSUserDefaults standardUserDefaults];
  [defaults synchronize];
  domain = [[defaults persistentDomainForName: NSGlobalDomain] mutableCopy];

  [domain setObject: indexedPaths forKey: @"GSMetadataIndexablePaths"];
  [domain setObject: excludedPaths forKey: @"GSMetadataExcludedPaths"];  
  [domain setObject: excludedSuffixes forKey: @"GSMetadataExcludedSuffixes"];  
  [domain setObject: [NSNumber numberWithBool: indexingEnabled] 
             forKey: @"GSMetadataIndexingEnabled"];  

  [defaults setPersistentDomain: domain forName: NSGlobalDomain];
  [defaults synchronize];
  RELEASE (domain);  

  info = [NSMutableDictionary dictionary];

  [info setObject: indexedPaths forKey: @"GSMetadataIndexablePaths"];
  [info setObject: excludedPaths forKey: @"GSMetadataExcludedPaths"];  
  [info setObject: excludedSuffixes forKey: @"GSMetadataExcludedSuffixes"];  
  [info setObject: [NSNumber numberWithBool: indexingEnabled] 
           forKey: @"GSMetadataIndexingEnabled"];  

  [dnc postNotificationName: @"GSMetadataIndexedDirectoriesChanged"
	 								   object: nil 
                   userInfo: info];

  RELEASE (arp);
}

//
// Search Results
//
- (IBAction)searchResButtAction:(id)sender
{
  if (sender == searchResApply) {
    [searchResEditor applyChanges];
  } else {
    [searchResEditor revertChanges];
  } 
}

- (void)searchResultDidStartEditing
{
  [searchResRevert setEnabled: YES];
  [searchResApply setEnabled: YES];
  searchResultsReply = NSUnselectCancel;
}

- (void)searchResultDidEndEditing
{
  [searchResRevert setEnabled: NO];
  [searchResApply setEnabled: NO];
  searchResultsReply = NSUnselectNow;
}

@end


