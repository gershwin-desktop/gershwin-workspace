/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* (T-041) The Workspace's own store engine, reused from DSStore/ with the
 * fixes its review found, kept as the tests' reference: it crafts stores
 * for the robustness tests and referees GWDSStore against the Finder's
 * stores (t_DSStoreParity).  GWCore ships one engine, GWDSStore; the two
 * read and write the same records.  A test includes this file once. */

#include "DSBuddyAllocator.m"
#include "DSStore.m"
#include "DSStoreEntry.m"
#include "SimpleColor.m"
