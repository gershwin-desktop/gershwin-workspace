/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Shared helpers of the two spikes: a synthetic folder, timing, memory. */

#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define kSpikeRuns 5
#define kSpikeItems 10000
#define kSpikeChildren 1000

@interface SpikeItem : NSObject
@property(nonatomic, copy) NSString *name;
@property(nonatomic) unsigned long long size;
@property(nonatomic, strong) NSDate *date;
@property(nonatomic, strong) NSMutableArray *children; /* nil for a file */
@end

@implementation SpikeItem
/* The browser hands the cell's object value back to the delegate as the
 * item, so an item that is its own value must print as its name. */
- (NSString *)description {
  return _name;
}
@end

/* Every tenth item is a folder.  Only the first folder gets 1000 children
 * built up front, which is the one the expand measurement opens. */
static NSMutableArray *SpikeMakeItems(NSUInteger count, NSString *prefix) {
  static const char *words[] = {"report",  "photo", "invoice", "notes", "backup",
                                "archive", "draft", "budget",  "scan",  "music"};
  NSMutableArray *items = [NSMutableArray arrayWithCapacity:count];
  srandom(42);
  for (NSUInteger i = 0; i < count; i++) {
    SpikeItem *item = [[SpikeItem alloc] init];
    BOOL folder = (i % 10) == 0;
    item.name = [NSString stringWithFormat:@"%@%s %lu%@", prefix, words[random() % 10],
                                           (unsigned long)(random() % 100000), folder ? @"" : @".txt"];
    item.size = (unsigned long long)random() % 50000000;
    item.date = [NSDate dateWithTimeIntervalSinceReferenceDate:(NSTimeInterval)(random() % 400000000)];
    if (folder) {
      item.children = [NSMutableArray array];
    }
    [items addObject:item];
  }
  return items;
}

static double SpikeNow(void) {
  return [NSDate timeIntervalSinceReferenceDate];
}

/* Resident set size in kilobytes, from /proc (Linux only; the spike is run
 * in the Linux chroot). */
static long SpikeRSSKB(void) {
  FILE *f = fopen("/proc/self/status", "r");
  char line[256];
  long kb = -1;
  if (f == NULL) {
    return -1;
  }
  while (fgets(line, sizeof line, f) != NULL) {
    if (sscanf(line, "VmRSS: %ld kB", &kb) == 1) {
      break;
    }
  }
  fclose(f);
  return kb;
}

static int SpikeCompareDouble(const void *a, const void *b) {
  double x = *(const double *)a;
  double y = *(const double *)b;
  return (x > y) - (x < y);
}

static double SpikeMedian(double *values, int n) {
  qsort(values, (size_t)n, sizeof(double), SpikeCompareDouble);
  return values[n / 2];
}

/* Run a block kSpikeRuns times, each timed with a forced display of the
 * window so drawing is included; print the median in milliseconds. */
static void SpikeMeasure(const char *label, NSWindow *window, void (^setup)(void),
                         void (^action)(void)) {
  double t[kSpikeRuns];
  for (int i = 0; i < kSpikeRuns; i++) {
    if (setup != NULL) {
      setup();
      [window display];
    }
    /* A pool per run, as the event loop provides one per event. */
    @autoreleasepool {
      double start = SpikeNow();
      @try {
        action();
        [window display];
      } @catch (NSException *e) {
        printf("%-34s EXCEPTION %s\n", label, [[e description] UTF8String]);
        return;
      }
      t[i] = (SpikeNow() - start) * 1000.0;
    }
  }
  printf("%-34s median %8.1f ms  (", label, SpikeMedian(t, kSpikeRuns));
  for (int i = 0; i < kSpikeRuns; i++) {
    printf("%s%.1f", i ? " " : "", t[i]);
  }
  printf(")\n");
  fflush(stdout);
}
