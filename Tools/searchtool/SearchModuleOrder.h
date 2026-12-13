/*
 * SearchModuleOrder.h - the order the search tool asks its modules in.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef SEARCH_MODULE_ORDER_H
#define SEARCH_MODULE_ORDER_H

#import <Foundation/Foundation.h>

/* The modules, cheapest check first: those that look only at what the
 * directory listing gives, then those that ask the metadata store
 * (-metadataModule), then those that read the file (-readsFileContents).
 * Modules of the same cost keep their order. */
NSArray *GWSearchModulesCheapestFirst(NSArray *modules);

#endif
