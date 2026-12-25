/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* One package rule (Q-A-0270) and no opening of FIFOs, sockets or devices
 * (Q-A-0224). */

#import "CoreTestSupport.h"
#import "GWItemInfo.h"
#import "Testing.h"
#import <sys/socket.h>
#import <sys/stat.h>
#import <sys/un.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *folder = MakeTempFolder();
  MakeFolder(folder, @"Tool.app");
  MakeFolder(folder, @"Plain");
  MakeFolder(folder, @"Flagged");
  WriteFile(folder, @"fake.app", 10);

  START_SET("Q-A-0270 one package rule")
  PASS(GWPathIsPackage([folder stringByAppendingPathComponent:@"Tool.app"]),
       "a folder named .app is a package")
  PASS(!GWPathIsPackage([folder stringByAppendingPathComponent:@"Plain"]), "a plain folder is not")
  PASS(!GWPathIsPackage([folder stringByAppendingPathComponent:@"fake.app"]),
       "a file named .app is not")
  NSString *flagged = [folder stringByAppendingPathComponent:@"Flagged"];
  NSMutableData *info = [NSMutableData dataWithLength:32];
  ((unsigned char *)[info mutableBytes])[8] = 0x20;
  GWWriteFinderInfo(flagged, info);
  PASS(GWPathIsPackage(flagged), "the has-bundle flag makes a package whatever the name")
  PASS([[GWItem itemAtPath:flagged] isPackage], "the item says the same")
  PASS([[GWItem itemAtPath:[folder stringByAppendingPathComponent:@"Tool.app"]] isPackage],
       "also by extension")
  PASS(GWNameIsPackage(@"x.bundle") && !GWNameIsPackage(@"x.txt"), "the extension list")
  /* As the old application shows them in columns: these are opened as one
   * item, and the others are folders to look into. */
  for (NSString *name in @[
         @"x.plugin",  @"x.service",      @"x.prefPane",   @"x.gorm",        @"x.nib",
         @"x.rtfd",    @"x.wdgt",         @"x.xcodeproj",  @"x.xcworkspace", @"x.playground",
         @"x.saver",   @"x.kext",         @"x.mdimporter", @"x.qlgenerator", @"x.component",
         @"x.appex",   @"x.xpc",          @"x.dSYM",       @"x.pages",       @"x.key",
         @"x.numbers", @"x.photoslibrary"
       ]) {
    PASS(GWNameIsPackage(name), "%s is a package", [name UTF8String])
  }
  for (NSString *name in @[
         @"x.framework", @"x.gwext", @"x.pkg", @"x.mpkg", @"x.docset", @"x.colorPicker",
         @"x.sparsebundle", @"x.lproj", @"x.palette", @"x.inspector", @"x.tool", @"x.localized"
       ]) {
    PASS(!GWNameIsPackage(name), "%s is a folder", [name UTF8String])
  }
  END_SET("Q-A-0270 one package rule")

  START_SET("Q-A-0224 no opening of FIFOs or devices")
  NSString *fifo = [folder stringByAppendingPathComponent:@"pipe"];
  mkfifo([fifo fileSystemRepresentation], 0600);
  NSString *sock = [folder stringByAppendingPathComponent:@"s"];
  int fd = socket(AF_UNIX, SOCK_STREAM, 0);
  struct sockaddr_un address;
  memset(&address, 0, sizeof(address));
  address.sun_family = AF_UNIX;
  strncpy(address.sun_path, [sock fileSystemRepresentation], sizeof(address.sun_path) - 1);
  bind(fd, (struct sockaddr *)&address, sizeof(address));
  NSString *link = [folder stringByAppendingPathComponent:@"link"];
  [[NSFileManager defaultManager] createSymbolicLinkAtPath:link
                                       withDestinationPath:fifo
                                                     error:NULL];
  PASS(!GWPathOpensContents(fifo), "a FIFO is not opened")
  PASS(!GWPathOpensContents(sock), "a socket is not opened")
  PASS(!GWPathOpensContents(@"/dev/null"), "a device is not opened")
  PASS(!GWPathOpensContents(link), "nor a link that leads to a FIFO")
  PASS(GWPathOpensContents([folder stringByAppendingPathComponent:@"fake.app"]), "a file is")
  PASS(GWPathOpensContents(folder), "a folder is")
  PASS(GWPathOpensContents([folder stringByAppendingPathComponent:@"nothing"]),
       "a missing path is left to the system to report")
  close(fd);
  END_SET("Q-A-0224 no opening of FIFOs or devices")

  RemoveFolder(folder);
  [pool release];
  return 0;
}
