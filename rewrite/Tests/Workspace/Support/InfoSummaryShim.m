/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The summary window's own source, built with ARC like the application, so
 * a test reaches what it works out from its items without making a
 * window. */

#include "GWInspectorSummary.m"

/* A summary that was never given a window, over infos for paths. */
id ShimSummary(NSArray *paths, NSArray *infos)
{
  GWInspectorSummary *summary = [GWInspectorSummary alloc];
  [summary setValue:paths forKey:@"_paths"];
  [summary setValue:infos forKey:@"_infos"];
  return summary;
}

NSInteger ShimCommonLabel(id summary)
{
  return [(GWInspectorSummary *)summary commonLabel];
}

NSArray *ShimKindLines(id summary)
{
  return [(GWInspectorSummary *)summary kindLines];
}

NSString *ShimLockText(id summary)
{
  return [(GWInspectorSummary *)summary lockText];
}

/* What choosing the label with tag writes, without the window. */
void ShimChooseLabel(id summary, NSInteger tag)
{
  [(GWInspectorSummary *)summary labelItems:(GWLabel)tag];
}
