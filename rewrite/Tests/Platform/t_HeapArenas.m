/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The threads of the application share two heaps (S-PLAT-654).  glibc
 * gives each thread that runs beside others a heap of its own, and what
 * is freed in one stays in the process; the limit is set before the first
 * thread is started.  Counted from the allocator's own report. */

#import "GWIdleHeapTrim.h"
#import "Testing.h"

#if defined(__GLIBC__)
#include <malloc.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>

enum { Threads = 6 };

static pthread_mutex_t Lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t Changed = PTHREAD_COND_INITIALIZER;
static int Allocated;
static BOOL Done;

/* Allocates, then stays until all have: a heap of a thread that ended is
 * given to the next one, which would hide the count. */
static void *Allocate(void *unused)
{
  void *block = malloc(1000);
  pthread_mutex_lock(&Lock);
  Allocated++;
  pthread_cond_broadcast(&Changed);
  while (!Done) {
    pthread_cond_wait(&Changed, &Lock);
  }
  pthread_mutex_unlock(&Lock);
  free(block);
  return NULL;
}

static int Heaps(void)
{
  char *text = NULL;
  size_t length = 0;
  FILE *stream = open_memstream(&text, &length);
  malloc_info(0, stream);
  fclose(stream);
  int heaps = 0;
  for (const char *at = text; (at = strstr(at, "<heap nr=")) != NULL; at++) {
    heaps++;
  }
  free(text);
  return heaps;
}
#endif

int main(void)
{
  /* As in the application: first thing, before any thread. */
  BOOL limited = GWLimitHeapArenas();
  @autoreleasepool {
    START_SET("S-PLAT-654 two heaps for all threads")
#if defined(__GLIBC__)
    PASS(limited, "glibc takes the limit");
    pthread_t threads[Threads];
    for (int i = 0; i < Threads; i++) {
      pthread_create(&threads[i], NULL, Allocate, NULL);
    }
    pthread_mutex_lock(&Lock);
    while (Allocated < Threads) {
      pthread_cond_wait(&Changed, &Lock);
    }
    pthread_mutex_unlock(&Lock);
    int heaps = Heaps();
    PASS(heaps <= 2, "%d threads allocating at once use at most two heaps (%d)", Threads, heaps);
    pthread_mutex_lock(&Lock);
    Done = YES;
    pthread_cond_broadcast(&Changed);
    pthread_mutex_unlock(&Lock);
    for (int i = 0; i < Threads; i++) {
      pthread_join(threads[i], NULL);
    }
#else
    PASS(!limited, "no such limit on this system, and nothing is done");
#endif
    END_SET("S-PLAT-654 two heaps for all threads")
  }
  return 0;
}
