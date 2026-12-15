/* ISOWriteHandler.m
 *
 * Copyright (C) 2026 Free Software Foundation, Inc.
 *
 * Handler for detecting and processing ISO file drops onto physical devices.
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

#import "ISOWriteHandler.h"
#import "ISOWriteOperation.h"
#import "BlockDeviceInfo.h"
#import "FSNode.h"

#import <AppKit/AppKit.h>
#import <GNUstepBase/GNUstep.h>


/* Singleton list of active operations */
static NSMutableArray *activeOperations = nil;

@implementation ISOWriteHandler

+ (void)initialize
{
  if (self == [ISOWriteHandler class]) {
    activeOperations = [[NSMutableArray alloc] init];
  }
}

+ (BOOL)isISOFile:(NSString *)path
{
  if (!path || [path length] == 0) {
    return NO;
  }
  
  NSString *ext = [[path pathExtension] lowercaseString];
  
  /* Common ISO/disk image extensions that can be written raw */
  NSSet *isoExtensions = [NSSet setWithObjects:
                          @"iso",
                          @"img",     /* Raw disk image */
                          nil];
  
  return [isoExtensions containsObject:ext];
}

+ (BOOL)isPhysicalDeviceNode:(FSNode *)node
{
  if (!node) {
    return NO;
  }
  
  /* Never the system disk, nor a device that cannot be written. */
  if (![node isMountPoint] || ![BlockDeviceInfo isBlockDeviceMountPoint:[node path]]) {
    return NO;
  }
  BlockDeviceInfo *info = [BlockDeviceInfo infoForMountPoint:[node path]];
  return info.isValid && !info.isSystemDisk && !info.isReadOnly;
}

+ (BOOL)canHandleISODrop:(NSString *)isoPath ontoNode:(FSNode *)targetNode
{

  NSString *reason = [self validationMessageForISODrop:isoPath ontoNode:targetNode];
  if (reason) {
    return NO;
  }

  return YES;
}

+ (NSString *)validationMessageForISODrop:(NSString *)isoPath ontoNode:(FSNode *)targetNode
{
  /* Check if it's an ISO file */
  if (![self isISOFile:isoPath]) {
    return NSLocalizedString(@"Not an ISO or supported disk image file.", "");
  }

  /* Check if target is a physical device mount point */
  if (![self isPhysicalDeviceNode:targetNode]) {
    return NSLocalizedString(@"Target is not a physical device mount point.", "");
  }

  /* Check if we can validate the operation */
  NSString *error = [ISOWriteOperation validateISOPath:isoPath
                                         forMountPoint:[targetNode path]];
  if (error) {
    return error; /* return the validation error produced by ISOWriteOperation */
  }

  return nil; /* Valid */
}

+ (BOOL)handleISODrop:(NSString *)isoPath ontoNode:(FSNode *)targetNode
{
  /* Validate first */
  if (![self canHandleISODrop:isoPath ontoNode:targetNode]) {
    return NO;
  }
  
  /* Get device path for this mount point (might be partition) */
  NSString *mountedDevicePath = [BlockDeviceInfo devicePathForMountPoint:[targetNode path]];
  if (!mountedDevicePath) {
    return NO;
  }
  
  /* If it's a partition, get the parent device - we'll write to the whole disk */
  NSString *devicePath = [BlockDeviceInfo parentDeviceForPartition:mountedDevicePath];
  if (!devicePath) {
    /* Not a partition, use as-is */
    devicePath = mountedDevicePath;
  }
  
  
  /* Check if we already have an operation for this device. One stays in
   * the list until it has finished, which the writing thread reports to
   * the main thread long after it was started. */
  @synchronized(activeOperations) {
    NSUInteger i = [activeOperations count];

    while (i-- > 0) {
      ISOWriteOperation *op = [activeOperations objectAtIndex:i];

      if (ISOWriteStateIsFinished([op state])) {
        [activeOperations removeObjectAtIndex:i];
      }
    }
  }
  for (ISOWriteOperation *op in activeOperations) {
    if ([[op devicePath] isEqualToString:devicePath]) {
      NSRunAlertPanel(
        NSLocalizedString(@"Operation In Progress", @""),
        NSLocalizedString(@"An ISO write operation is already in progress for this device.", @""),
        NSLocalizedString(@"OK", @""),
        nil, nil);
      return NO;
    }
  }
  
  /* Check if target filesystem is writable */
  BOOL targetIsWritable = [targetNode isWritable];
  
  /* Prompt user: "Write ISO to device or copy to folder?" */
  NSString *deviceName = [devicePath lastPathComponent];
  NSString *message;
  
  if ([devicePath isEqualToString:mountedDevicePath]) {
    /* Dropped directly on device */
    if (targetIsWritable) {
      message = [NSString stringWithFormat:
        @"You dropped an ISO file onto a device mount point.\n\n"
        @"Would you like to:\n"
        @"  - Write the ISO image directly to %@ (ALL PARTITIONS on this device will be ERASED and unmounted)\n"
        @"  - Copy the ISO file to the mounted filesystem",
        deviceName];
    } else {
      message = [NSString stringWithFormat:
        @"You dropped an ISO file onto a device mount point.\n\n"
        @"The mounted filesystem is read-only (cannot copy files to it).\n\n"
        @"Do you want to write the ISO image directly to %@?\n"
        @"WARNING: ALL PARTITIONS on this device will be ERASED and unmounted.",
        deviceName];
    }
  } else {
    /* Dropped on a partition - make it clear we'll erase the whole disk */
    if (targetIsWritable) {
      message = [NSString stringWithFormat:
        @"You dropped an ISO file onto a partition mount point.\n\n"
        @"IMPORTANT: Writing will affect the ENTIRE PHYSICAL DEVICE %@\n\n"
        @"Would you like to:\n"
        @"  - Write the ISO image to the entire device %@ (ALL PARTITIONS including this one will be ERASED and unmounted)\n"
        @"  - Copy the ISO file to this partition's filesystem",
        deviceName, deviceName];
    } else {
      message = [NSString stringWithFormat:
        @"You dropped an ISO file onto a partition mount point.\n\n"
        @"The mounted filesystem is read-only (cannot copy files to it).\n\n"
        @"IMPORTANT: Writing will affect the ENTIRE PHYSICAL DEVICE %@\n\n"
        @"Do you want to write the ISO image to device %@?\n"
        @"WARNING: ALL PARTITIONS including this one will be ERASED and unmounted.",
        deviceName, deviceName];
    }
  }
  
  NSInteger choice;
  
  if (targetIsWritable) {
    /* Offer both options, but make Cancel the default (third button) */
    choice = NSRunAlertPanel(
      NSLocalizedString(@"ISO File Dropped", @""),
      @"%@",
      NSLocalizedString(@"Cancel", @""),           /* Default button */
      NSLocalizedString(@"Copy File", @""),        /* Alternate */
      NSLocalizedString(@"Write to Device", @""),  /* Other */
      message);
    
    if (choice == NSAlertDefaultReturn) {
      /* User cancelled */
      return YES; /* But we did handle it (by cancelling) */
    }
    
    if (choice == NSAlertAlternateReturn) {
      /* User chose to copy file instead - return NO so normal copy proceeds */
      return NO;
    }
    
    /* If we get here, user chose "Write to Device" (Other button) */
  } else {
    /* Only offer Write or Cancel since filesystem is not writable */
    choice = NSRunAlertPanel(
      NSLocalizedString(@"ISO File Dropped", @""),
      @"%@",
      NSLocalizedString(@"Cancel", @""),           /* Default button */
      NSLocalizedString(@"Write to Device", @""),  /* Alternate */
      nil,                                          /* No third button */
      message);
    
    if (choice == NSAlertDefaultReturn) {
      /* User cancelled */
      return YES; /* But we did handle it (by cancelling) */
    }
    
    /* If we get here, user chose "Write to Device" (Alternate button) */
  }
  
  /* User chose to write to device */
  ISOWriteOperation *operation = [[ISOWriteOperation alloc]
                                  initWithISOPath:isoPath
                                  targetDevice:devicePath];
  
  /* Add to active operations */
  @synchronized(activeOperations) {
    [activeOperations addObject:operation];
  }
  
  /* Start the operation (shows confirmation dialog, then writes). The list
   * keeps it alive until it has finished, so the reports its writing thread
   * sends to the main thread always find it. */
  [operation startWithConfirmation];
  RELEASE(operation);
  
  return YES;
}

+ (NSArray *)activeOperations
{
  @synchronized(activeOperations) {
    return [[activeOperations copy] autorelease];
  }
}

@end
