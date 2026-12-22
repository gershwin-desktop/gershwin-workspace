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

/* Where a real CoreFoundation is present its CF types are C structs, not
 * the Foundation classes, so a Foundation object crosses into the Core
 * Services C API (and back) through these.  Only the pointer travels: the
 * streams hand back exactly what the caller gave them.  Without a
 * CoreFoundation the CF types above are the Foundation classes and the
 * conversions are identities.  The run loop mode is spelled as the
 * Foundation constant on both sides, because a real kCFRunLoopDefaultMode
 * is not an NSString the streams could message. */
#if __has_include(<CoreFoundation/CFBase.h>)
#define GW_CF_ARRAY(x) ((__bridge CFArrayRef)(x))
#define GW_NS_ARRAY(x) ((__bridge NSArray *)(x))
#define GW_CF_RUNLOOP(x) ((__bridge CFRunLoopRef)(x))
#define GW_NS_RUNLOOP(x) ((__bridge NSRunLoop *)(x))
#define GW_CF_STRING(x) ((__bridge CFStringRef)(x))
#define GW_NS_STRING(x) ((__bridge NSString *)(x))
#define GW_CF_DICT(x) ((__bridge CFDictionaryRef)(x))
#define GW_NS_DICT(x) ((__bridge NSDictionary *)(x))
#define GW_NS_URL(x) ((__bridge NSURL *)(x))
#else
#define GW_CF_ARRAY(x) (x)
#define GW_NS_ARRAY(x) (x)
#define GW_CF_RUNLOOP(x) (x)
#define GW_NS_RUNLOOP(x) (x)
#define GW_CF_STRING(x) (x)
#define GW_NS_STRING(x) (x)
#define GW_CF_DICT(x) (x)
#define GW_NS_DICT(x) (x)
#define GW_NS_URL(x) (x)
#endif
#define GW_RUNLOOP_DEFAULT_MODE GW_CF_STRING(NSDefaultRunLoopMode)
/* NULL is the default allocator; the real kCFAllocatorDefault symbol would
 * need the program to link CoreFoundation just for this one argument. */
#define GW_ALLOCATOR_DEFAULT ((CFAllocatorRef)NULL)
