/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The few C-level types and names of the documented public API that the
 * Core Services shapes need.  GNUstep base has no CoreFoundation, so the
 * collection and string types are the Foundation classes (they are the
 * same objects under toll-free bridging).  Nothing here is defined where a
 * real CoreFoundation is present. */

#import <Foundation/Foundation.h>

#if !__has_include(<CoreFoundation/CFBase.h>)

#ifndef GW_CF_TYPES_DEFINED
#define GW_CF_TYPES_DEFINED

typedef unsigned char Boolean;
typedef uint32_t UInt32;
typedef uint64_t UInt64;
typedef long CFIndex;
typedef double CFTimeInterval;
typedef const void *CFAllocatorRef;
typedef NSArray *CFArrayRef;
typedef NSDictionary *CFDictionaryRef;
typedef NSString *CFStringRef;
typedef NSURL *CFURLRef;
typedef NSRunLoop *CFRunLoopRef;
typedef CFStringRef CFRunLoopMode;
typedef const void *(*CFAllocatorRetainCallBack)(const void *info);
typedef void (*CFAllocatorReleaseCallBack)(const void *info);
typedef CFStringRef (*CFAllocatorCopyDescriptionCallBack)(const void *info);

#define kCFAllocatorDefault ((CFAllocatorRef)NULL)
#define kCFRunLoopDefaultMode NSDefaultRunLoopMode
#define kCFRunLoopCommonModes NSRunLoopCommonModes

static inline CFRunLoopRef CFRunLoopGetCurrent(void)
{
  return [NSRunLoop currentRunLoop];
}

static inline CFRunLoopRef CFRunLoopGetMain(void)
{
  return [NSRunLoop mainRunLoop];
}

#endif
#endif
