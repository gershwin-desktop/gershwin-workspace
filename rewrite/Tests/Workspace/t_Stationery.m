/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Opening a stationery pad opens a fresh copy, never the pad (S-VIEW-365,
 * Q-B-0241, Q-B-0057): the copy sits beside the pad as "<name> copy",
 * keeps its type, creator, label and comment, and is no pad itself; the
 * pad is untouched. */

#import "GWStationery.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#import <GWCore/GWCore.h>
#include <unistd.h>

static NSData *InfoWith(const char *type, const char *creator, unsigned flags)
{
  NSMutableData *info = [NSMutableData dataWithLength:32];
  memcpy([info mutableBytes], type, 4);
  memcpy((char *)[info mutableBytes] + 4, creator, 4);
  unsigned char *bytes = [info mutableBytes];
  bytes[8] = (flags >> 8) & 0xFF;
  bytes[9] = flags & 0xFF;
  return info;
}

int main(void)
{
  @autoreleasepool {
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *folder = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"t_Stationery-%d", getpid()]];
    [files createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *pad = [folder stringByAppendingPathComponent:@"Letter.txt"];
    NSString *plain = [folder stringByAppendingPathComponent:@"Plain.txt"];
    [@"Dear" writeToFile:pad atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    [@"Plain" writeToFile:plain atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    unsigned label = 2 << 1; /* a colour label sits in bits 1 to 3 of the flags */
    GWWriteFinderInfo(pad, InfoWith("TEXT", "ttxt", GWFinderFlagStationery | label));
    NSString *reason = nil;
    [GWItemInfo setComment:@"Use for letters" ofPath:pad error:&reason];

    START_SET("a pad")
    PASS(GWStationeryIsPad(pad), "the flag makes a pad");
    PASS(!GWStationeryIsPad(plain), "a file without it is not");
    PASS(!GWStationeryIsPad(folder), "a folder never is");
    PASS(GWStationeryOpenTarget(plain) == plain, "an ordinary file opens as itself");

    NSString *copy = GWStationeryOpenTarget(pad);
    PASS([copy isEqualToString:[folder stringByAppendingPathComponent:@"Letter copy.txt"]],
         "the copy is beside the pad, named like a duplicate (%s)", [copy UTF8String]);
    PASS([[NSString stringWithContentsOfFile:copy encoding:NSUTF8StringEncoding
                                       error:NULL] isEqualToString:@"Dear"],
         "with the pad's content");
    NSData *info = GWReadFinderInfo(copy);
    PASS(info != nil && memcmp([info bytes], "TEXT", 4) == 0 &&
             memcmp((const char *)[info bytes] + 4, "ttxt", 4) == 0,
         "it keeps type and creator");
    PASS((GWFinderFlagsOf(info) & GWFinderFlagLabelMask) == label, "and the label");
    PASS((GWFinderFlagsOf(info) & GWFinderFlagStationery) == 0, "but is no pad");
    PASS([[GWItemInfo infoForPath:copy].comment isEqualToString:@"Use for letters"],
         "it keeps the comment");
    PASS(GWStationeryIsPad(pad), "the pad is still a pad");
    PASS([[NSString stringWithContentsOfFile:pad encoding:NSUTF8StringEncoding
                                       error:NULL] isEqualToString:@"Dear"],
         "and untouched");

    NSString *second = GWStationeryOpenTarget(pad);
    PASS([second isEqualToString:[folder stringByAppendingPathComponent:@"Letter copy 2.txt"]],
         "the next open makes the next copy (%s)", [second UTF8String]);
    PASS(GWStationeryOpenTarget(copy) == copy, "a copy opens as itself");
    END_SET("a pad")

    START_SET("no place beside the pad")
    NSString *locked = [folder stringByAppendingPathComponent:@"locked"];
    [files createDirectoryAtPath:locked withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *lockedPad = [locked stringByAppendingPathComponent:@"Memo.txt"];
    [@"Memo" writeToFile:lockedPad atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    GWWriteFinderInfo(lockedPad, InfoWith("TEXT", "ttxt", GWFinderFlagStationery));
    [files setAttributes:@{NSFilePosixPermissions : @(0555)} ofItemAtPath:locked error:NULL];
    NSString *elsewhere = GWStationeryOpenTarget(lockedPad);
    if (geteuid() == 0) {
      PASS(elsewhere != nil, "as root the folder is writable anyway");
    }
    else {
      PASS(elsewhere != nil && ![elsewhere hasPrefix:locked] &&
               [[NSString stringWithContentsOfFile:elsewhere
                                          encoding:NSUTF8StringEncoding
                                             error:NULL] isEqualToString:@"Memo"],
           "a folder that cannot be written to: the copy goes to a folder of temporary files (%s)",
           [elsewhere UTF8String]);
      PASS(!GWStationeryIsPad(elsewhere ?: @"/nonexistent"), "and is no pad");
    }
    [files setAttributes:@{NSFilePosixPermissions : @(0755)} ofItemAtPath:locked error:NULL];
    if (elsewhere != nil && ![elsewhere hasPrefix:locked]) {
      [files removeItemAtPath:elsewhere error:NULL];
    }
    END_SET("no place beside the pad")

    [files removeItemAtPath:folder error:NULL];
  }
  return 0;
}
