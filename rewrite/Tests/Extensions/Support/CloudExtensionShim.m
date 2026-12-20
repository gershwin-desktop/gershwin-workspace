/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Cloud extension's own source, built with ARC like the extension, so a
 * test drives its menu actions with a stand-in client and host. */

#include "GWCloudExtension.m"

Class ShimCloudExtensionClass(void)
{
  return [GWCloudExtension class];
}
