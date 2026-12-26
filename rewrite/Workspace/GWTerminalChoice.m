/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWTerminalChoice.h"
#import "GWExternalTool.h"

NSString *GWTerminalFolder(NSString *windowFolder, NSArray *selectedPaths, BOOL firstIsFolder)
{
  return ([selectedPaths count] == 1 && firstIsFolder) ? [selectedPaths objectAtIndex:0]
                                                       : windowFolder;
}

NSString *GWTerminalProgramName(NSString *preference)
{
  return [preference length] > 0 ? preference : @"xterm";
}

BOOL GWTerminalUsesApplication(BOOL service, NSString *preference, BOOL installed)
{
  return installed && (service || [GWTerminalProgramName(preference) isEqualToString:@"xterm"]);
}

NSString *GWTerminalProgram(NSString *preference)
{
  NSString *program = GWTerminalProgramName(preference);
  if ([program isAbsolutePath]) {
    return [[NSFileManager defaultManager] isExecutableFileAtPath:program] ? program : nil;
  }
  return GWFindTool(program);
}
