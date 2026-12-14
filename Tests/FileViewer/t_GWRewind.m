/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Rewind against a fixture tree laid out as ZFS shows a dataset: the
 * snapshots under <root>/.zfs/snapshot/<name>, each a full copy of the
 * dataset as it was. */

#import "Testing.h"
#import <Foundation/Foundation.h>

#include "../../Workspace/FileViewer/GWRewind.m"
#include "GWTestTemporaryDirectory.h"

static NSFileManager *fm;

static void
makeDir(NSString *path)
{
  [fm createDirectoryAtPath: path withIntermediateDirectories: YES attributes: nil error: NULL];
}

static void
makeFile(NSString *path, NSString *contents)
{
  makeDir([path stringByDeletingLastPathComponent]);
  [contents writeToFile: path atomically: NO encoding: NSUTF8StringEncoding error: NULL];
}

static NSString *
readFile(NSString *path)
{
  return [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: NULL];
}

static NSArray *
namesOf(NSArray *snapshots)
{
  NSMutableArray *names = [NSMutableArray array];
  NSEnumerator *e = [snapshots objectEnumerator];
  GWRewindSnapshot *s;

  while ((s = [e nextObject]) != nil)
    {
      [names addObject: [s name]];
    }
  return names;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *home;
  NSString *snaps;
  NSString *docs;
  NSString *plain;
  NSArray *list;
  NSDate *date;
  NSDateComponents *c;
  NSString *restored;
  NSError *error = nil;
  NSString *tool;
  GWRewindSchedule *schedule;

  fm = [NSFileManager defaultManager];
  home = [GWTestTemporaryDirectory() stringByAppendingPathComponent: @"home"];
  snaps = [home stringByAppendingPathComponent: @".zfs/snapshot"];
  docs = [home stringByAppendingPathComponent: @"Documents"];
  plain = [GWTestTemporaryDirectory() stringByAppendingPathComponent: @"plain/sub"];

  /* Names. */
  date = GWRewindDateFromSnapshotName(@"rewind-20261213-143005");
  c = [[NSCalendar currentCalendar]
        components: NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit
                    | NSHourCalendarUnit | NSMinuteCalendarUnit | NSSecondCalendarUnit
          fromDate: date];
  PASS(date != nil && [c year] == 2026 && [c month] == 12 && [c day] == 13
       && [c hour] == 14 && [c minute] == 30 && [c second] == 5,
       "a rewind name is the local time it was taken");
  PASS(GWRewindDateFromSnapshotName(@"daily-2026") == nil, "another name has no date");
  PASS(GWRewindDateFromSnapshotName(@"rewind-20261313-143005") == nil,
       "month 13 is not a date");
  PASS(GWRewindDateFromSnapshotName(@"rewind-20261213-143005x") == nil,
       "trailing characters are not the rewind form");
  PASS(GWRewindDateFromSnapshotName(@"rewind-2026121a-143005") == nil,
       "letters in the digits are not the rewind form");

  /* No ZFS: nothing to offer. */
  makeDir(plain);
  PASS(GWRewindSnapshotRoot(plain) == nil, "a folder without .zfs above it has no root");
  PASS([GWRewindSnapshotsOfFolder(plain) count] == 0, "and no snapshots");

  /* The dataset. */
  makeFile([docs stringByAppendingPathComponent: @"Report.txt"], @"now");
  makeFile([snaps stringByAppendingPathComponent:
                    @"rewind-20261212-090000/Documents/Report.txt"], @"friday");
  makeFile([snaps stringByAppendingPathComponent:
                    @"rewind-20261213-100000/Documents/Report.txt"], @"saturday");
  makeFile([snaps stringByAppendingPathComponent:
                    @"rewind-20261201-080000/Pictures/Cat.png"], @"cat");
  makeDir([snaps stringByAppendingPathComponent: @"manual/Documents"]);
  makeDir([snaps stringByAppendingPathComponent: @"before-upgrade/Documents"]);

  PASS_EQUAL(GWRewindSnapshotRoot(docs), home, "the root is the folder holding .zfs/snapshot");
  PASS_EQUAL(GWRewindSnapshotRoot(home), home, "the root of the root is itself");
  PASS(GWRewindSnapshotRoot([snaps stringByAppendingPathComponent:
                                     @"rewind-20261212-090000/Documents"]) == nil,
       "a folder inside a snapshot has no snapshots of its own");

  list = GWRewindSnapshotsOfFolder(docs);
  PASS_EQUAL(namesOf(list),
             ([NSArray arrayWithObjects: @"rewind-20261213-100000", @"rewind-20261212-090000",
                                         @"before-upgrade", @"manual", nil]),
             "the snapshots the folder is in: dated newest first, then the rest by name");
  PASS([[list objectAtIndex: 0] isRewindSnapshot]
       && [[list lastObject] isRewindSnapshot] == NO
       && [[list lastObject] date] == nil,
       "rewind snapshots are told apart from others");
  PASS_EQUAL([[list objectAtIndex: 0] folderPath],
             [snaps stringByAppendingPathComponent: @"rewind-20261213-100000/Documents"],
             "each snapshot shows the folder as it was in it");

  /* Restore by copy, never replacing. */
  PASS_EQUAL(GWRewindRestorePath(@"Notes.txt", docs),
             [docs stringByAppendingPathComponent: @"Notes.txt"], "a free name is kept");
  PASS_EQUAL(GWRewindRestorePath(@"Report.txt", docs),
             [docs stringByAppendingPathComponent: @"Report (restored).txt"],
             "a taken name gets (restored) before its extension");

  restored = GWRewindRestoreItem([[[list objectAtIndex: 1] folderPath]
                                   stringByAppendingPathComponent: @"Report.txt"],
                                 docs, &error);
  PASS_EQUAL(restored, [docs stringByAppendingPathComponent: @"Report (restored).txt"],
             "restoring next to the current version keeps both");
  PASS_EQUAL(readFile(restored), @"friday", "the copy is the old version");
  PASS_EQUAL(readFile([docs stringByAppendingPathComponent: @"Report.txt"]), @"now",
             "the current version is untouched");
  restored = GWRewindRestoreItem([[[list objectAtIndex: 0] folderPath]
                                   stringByAppendingPathComponent: @"Report.txt"],
                                 docs, &error);
  PASS_EQUAL([restored lastPathComponent], @"Report (restored 2).txt",
             "a second restore counts on");
  PASS_EQUAL(GWRewindRestorePath(@"Archive", docs),
             [docs stringByAppendingPathComponent: @"Archive"], "folders keep their name too");

  restored = GWRewindRestoreItem([[snaps stringByAppendingPathComponent:
                                            @"rewind-20261201-080000"]
                                   stringByAppendingPathComponent: @"Pictures"],
                                 home, &error);
  PASS_EQUAL(readFile([restored stringByAppendingPathComponent: @"Cat.png"]), @"cat",
             "a folder comes back with what was in it");
  error = nil;
  PASS(GWRewindRestoreItem([snaps stringByAppendingPathComponent: @"manual/Nothing"], docs,
                           &error) == nil && error != nil,
       "a missing item fails with an error");

  /* The schedule. */
  tool = [GWTestTemporaryDirectory() stringByAppendingPathComponent: @"rewind"];
  PASS([GWRewindSchedule isAvailableForHome: home toolPath: tool] == NO,
       "no schedule without the rewind job");
  makeFile(tool, @"#!/bin/sh\n");
  [fm setAttributes: [NSDictionary dictionaryWithObject: [NSNumber numberWithShort: 0755]
                                                 forKey: NSFilePosixPermissions]
       ofItemAtPath: tool error: NULL];
  PASS([GWRewindSchedule isAvailableForHome: home toolPath: tool],
       "a schedule for a home that is a dataset, with the job there");
  PASS([GWRewindSchedule isAvailableForHome: docs toolPath: tool] == NO,
       "but not for a folder that is no dataset of its own");
  PASS([GWRewindSchedule isAvailableForHome: plain toolPath: tool] == NO,
       "nor without ZFS");

  schedule = [[[GWRewindSchedule alloc] initWithHome: home] autorelease];
  PASS([schedule isEnabled] == NO && [[schedule frequency] isEqual: @"hourly"]
       && [[schedule time] isEqual: @"02:00"] && [schedule keepDays] == 14
       && [schedule thinsOut] && [schedule snapshotsBeforeUpdate]
       && [schedule removesOldestWhenLow],
       "without a file the job's defaults apply");

  makeFile([home stringByAppendingPathComponent: @"Library/Rewind/Schedule"],
           @"# mine\nenabled=1\nfreq = daily\nat=07:30\nkeep=30\nthin=0\n"
           @"before=0\nlow=0\ncolor=blue\nfreq=daily trailing\nkeep=31\n");
  schedule = [[[GWRewindSchedule alloc] initWithHome: home] autorelease];
  PASS([schedule isEnabled] && [[schedule frequency] isEqual: @"daily"]
       && [[schedule time] isEqual: @"07:30"] && [schedule thinsOut] == NO
       && [schedule snapshotsBeforeUpdate] == NO && [schedule removesOldestWhenLow] == NO,
       "the file is read as the job reads it");
  PASS([schedule keepDays] == 14, "the last keep= counts, and 31 is not allowed");

  [schedule setFrequency: @"weekly"];
  [schedule setTime: @"23:15"];
  [schedule setKeepDays: 90];
  [schedule setThinsOut: YES];
  PASS([schedule writeWithError: &error], "the schedule is written");
  PASS_EQUAL(readFile([schedule schedulePath]),
             @"enabled=1\nfreq=weekly\nat=23:15\nkeep=90\nthin=1\nbefore=0\nlow=0\n"
             @"# mine\ncolor=blue\n",
             "every setting, then the lines it does not know");
  schedule = [[[GWRewindSchedule alloc] initWithHome: home] autorelease];
  PASS([[schedule frequency] isEqual: @"weekly"] && [[schedule time] isEqual: @"23:15"]
       && [schedule keepDays] == 90, "and read back the same");

  [schedule setTime: @"25:00"];
  error = nil;
  PASS([schedule writeWithError: &error] == NO && error != nil,
       "a time that is no time of day is refused");
  PASS_EQUAL(readFile([schedule schedulePath]),
             @"enabled=1\nfreq=weekly\nat=23:15\nkeep=90\nthin=1\nbefore=0\nlow=0\n"
             @"# mine\ncolor=blue\n",
             "and the file stays as it was");

  PASS([schedule requestSnapshotNowWithError: &error]
       && [fm fileExistsAtPath: [home stringByAppendingPathComponent:
                                        @"Library/Rewind/SnapshotNow"]],
       "a snapshot now is asked for with SnapshotNow");

  PASS([schedule status] == nil, "no status before the job wrote one");
  makeFile([home stringByAppendingPathComponent: @"Library/Rewind/Status"],
           @"count=3\nlatest=rewind-20261213-100000\nused=4096\n");
  PASS_EQUAL([[schedule status] objectForKey: @"count"], @"3", "the status is read");
  PASS_EQUAL([[schedule status] objectForKey: @"latest"], @"rewind-20261213-100000",
             "with the latest snapshot");

  [arp release];
  return 0;
}
