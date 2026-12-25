/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The operations controller's own source, built with ARC like the
 * application, so a test reaches the words it keeps in static helpers. */

#include "GWOperations.m"

NSString *ShimRefusalText(NSError *error)
{
  return RefusalText(error);
}

NSString *ShimProtocolState(GWOperationState state)
{
  return ProtocolState(state);
}

NSString *ShimProtocolType(GWOperationKind kind)
{
  return ProtocolType(kind);
}

NSString *ShimRecordTitle(NSString *prefix, GWUndoRecord *record)
{
  return RecordTitle([prefix isEqual:@"Undo"], record);
}

/* The request services are not part of this test. */
NSArray *GWRequestPaths(id list)
{
  return list;
}

void GWBecomeWorkspaceApplication(void)
{
}
