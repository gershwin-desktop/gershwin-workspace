/*
 * volume-label-helper - gives a disk's file system a new label (its name).
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 *
 * Usage: volume-label-helper <device> <fstype> <label>
 *
 * Run as root by Workspace through sudo. It checks its arguments and runs
 * the labeling program GWVolumeLabelTool.h names for the file system type.
 */

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "GWVolumeLabelTool.h"

static int fail(const char *message, const char *detail)
{
  fprintf(stderr, "%s%s%s\n", message, detail ? ": " : "", detail ? detail : "");
  return 1;
}

int main(int argc, char *argv[])
{
  const char *device;
  const char *fsType;
  const char *label;
  const GWVolumeLabelTool *tool;
  const unsigned char *p;
  char program[1024];
  const char *args[8];
  int n = 0;
  int i;

  if (argc != 4) {
    fprintf(stderr, "Usage: %s <device> <fstype> <label>\n", argv[0]);
    return 2;
  }
  device = argv[1];
  fsType = argv[2];
  label = argv[3];

  if (geteuid() != 0) {
    return fail("volume-label-helper must be run as root", NULL);
  }
  tool = GWVolumeLabelToolForFilesystem(fsType);
  if (tool == NULL) {
    return fail("Disks of this type cannot be renamed", fsType);
  }
  if (GWVolumeLabelIsDiskDevice(device) == 0) {
    return fail("Not a disk device", device);
  }
  /* A leading dash would be read as an option by some of the programs. */
  if (label[0] == '\0' || label[0] == '-') {
    return fail("The name cannot be empty or begin with a hyphen", NULL);
  }
  for (p = (const unsigned char *)label; *p != '\0'; p++) {
    if (*p < 0x20 || *p == 0x7F) {
      return fail("The name cannot contain control characters", NULL);
    }
  }
  if (GWVolumeLabelFits(tool, label) == 0) {
    return fail("The name is too long for this disk", NULL);
  }
  if (GWVolumeLabelToolPath(tool, program, sizeof(program)) == 0) {
    return fail("The program that renames this disk is not installed", tool->program);
  }

  args[n++] = program;
  for (i = 0; tool->verbs[i] != NULL; i++) {
    args[n++] = tool->verbs[i];
  }
  args[n++] = device;
  args[n++] = label;
  args[n] = NULL;

  /* Workspace hands over the name in UTF-8; the FAT and exFAT programs
   * convert it from the locale's character set, so they must read UTF-8
   * whatever locale the user runs in. */
  setenv("LC_ALL", "C.UTF-8", 1);
  execv(program, (char *const *)args);
  return fail("Cannot run the program that renames this disk", strerror(errno));
}
