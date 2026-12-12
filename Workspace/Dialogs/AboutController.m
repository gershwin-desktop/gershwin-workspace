/* AboutController.m
 *
 * Date: January 2026
 */

#import "AboutController.h"
#import "Workspace.h"
#import "../GWToolPath.h"
#import <GNUstepBase/GNUstep.h>
#ifndef _WIN32
#include <sys/utsname.h>
#include <X11/Xlib.h>
#endif

/* Simple NSWindow subclass that closes on Escape key */
@interface AboutWindow : NSWindow
@end

@implementation AboutWindow
- (void)keyDown:(NSEvent *)theEvent
{
  NSString *characters = [theEvent characters];
  if ([characters length] > 0 && [characters characterAtIndex: 0] == 0x01B) {
    [self performClose:nil];
    return;
  }
  [super keyDown: theEvent];
}
@end

@implementation AboutController

static AboutController *sharedController = nil;

+ (AboutController *)sharedController
{
  if (sharedController == nil) {
    sharedController = [AboutController new];
  }
  return sharedController;
}

- (id)init
{
  self = [super init];
  if (self) {
    [self createAboutWindow];
  }
  return self;
}

- (void)createAboutWindow
{
  NSRect rect = NSMakeRect(0, 0, 320, 420);
  unsigned int styleMask = NSTitledWindowMask | NSClosableWindowMask;
  
  aboutWindow = [[AboutWindow alloc] initWithContentRect:rect
                                            styleMask:styleMask
                                              backing:NSBackingStoreBuffered
                                                defer:YES];
  [aboutWindow setReleasedWhenClosed:YES];
  [aboutWindow setDelegate:self];
  [aboutWindow setTitle:_(@"About This Computer")];
  [aboutWindow center];

  NSView *contentView = [aboutWindow contentView];
  
  // Computer Image
  computerImageView = [[NSImageView alloc] initWithFrame:NSMakeRect(96, 290, 128, 128)];
  NSImage *image = [NSImage imageNamed:@"NSComputer"];
  if (!image) image = [NSImage imageNamed:@"FileManager"]; // Fallback
  [computerImageView setImage:image];
  [contentView addSubview:computerImageView];
  RELEASE(computerImageView);

  // Manufacturer label (small, above model)
  osVersionField = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 262, 280, 20)];
  [osVersionField setEditable:NO];
  [osVersionField setBezeled:NO];
  [osVersionField setBordered:NO];
  [osVersionField setDrawsBackground:NO];
  [osVersionField setSelectable:NO];
  [osVersionField setAlignment:NSCenterTextAlignment];
  [osVersionField setFont:[NSFont systemFontOfSize:12]];
  [contentView addSubview:osVersionField];
  RELEASE(osVersionField);

  // Model name (big)
  osNameField = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 238, 280, 24)];
  [osNameField setEditable:NO];
  [osNameField setBezeled:NO];
  [osNameField setBordered:NO];
  [osNameField setDrawsBackground:NO];
  [osNameField setSelectable:NO];
  [osNameField setAlignment:NSCenterTextAlignment];
  [osNameField setFont:[NSFont boldSystemFontOfSize:18]];
  [contentView addSubview:osNameField];
  RELEASE(osNameField);

  float y = 192;
  float labelX = 20;
  float valueX = 120;
  float width = 180;
  float labelWidth = 90;
  float rowHeight = 18;

  // Labels for system info
  NSArray *labels = @[_(@"Model"), _(@"Processor"), _(@"Memory"), _(@"OS"), _(@"Kernel"), _(@"X11 Server")];
  NSMutableArray *fields = [NSMutableArray array];

  for (NSString *labelText in labels) {
    NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(labelX, y, labelWidth, rowHeight)];
    [label setEditable:NO];
    [label setBezeled:NO];
    [label setBordered:NO];
    [label setDrawsBackground:NO];
    [label setSelectable:NO];
    [label setAlignment:NSRightTextAlignment];
    [label setFont:[NSFont boldSystemFontOfSize:11]];
    [label setStringValue:[labelText stringByAppendingString:@":"]];
    [contentView addSubview:label];
    RELEASE(label);

    NSTextField *value = [[NSTextField alloc] initWithFrame:NSMakeRect(valueX, y, width, rowHeight)];
    [value setEditable:NO];
    [value setBezeled:NO];
    [value setBordered:NO];
    [value setDrawsBackground:NO];
    [value setSelectable:NO];
    [value setFont:[NSFont systemFontOfSize:11]];
    [value setAlignment:NSLeftTextAlignment];
    [contentView addSubview:value];
    [fields addObject:value];
    RELEASE(value);

    y -= rowHeight;
  }

  modelNumberField = [fields objectAtIndex:0];
  processorField = [fields objectAtIndex:1];
  memoryField = [fields objectAtIndex:2];
  osField = [fields objectAtIndex:3];
  kernelField = [fields objectAtIndex:4];
  x11Field = [fields objectAtIndex:5];

  // Look for SystemProfiler app in .app bundles and in $PATH
  systemProfilerPath = nil;
  {
    NSWorkspace *ws = [NSWorkspace sharedWorkspace];
    NSString *path = [ws fullPathForApplication: @"SystemProfiler"];
    if (path == nil)
      {
        NSString *envPath = [[[NSProcessInfo processInfo] environment]
                              objectForKey: @"PATH"];
        for (NSString *dir in [envPath componentsSeparatedByString: @":"])
          {
            NSString *candidate = [dir stringByAppendingPathComponent: @"SystemProfiler"];
            if ([[NSFileManager defaultManager] isExecutableFileAtPath: candidate])
              {
                path = candidate;
                break;
              }
          }
      }
    if (path)
      {
        systemProfilerPath = [path copy];
        NSButton *moreInfo = [[NSButton alloc] initWithFrame:NSMakeRect(110, 20, 100, 24)];
        [moreInfo setTitle:_(@"More Info...")];
        [moreInfo setBezelStyle:NSRoundedBezelStyle];
        [moreInfo setTarget:self];
        [moreInfo setAction:@selector(moreInfo:)];
        [contentView addSubview:moreInfo];
        RELEASE(moreInfo);
      }
  }
}

- (void)updateSystemInfo
{
  NSDictionary *osRelease = [self parseOSRelease];
  NSString *osName = [osRelease objectForKey:@"NAME"] ?: [osRelease objectForKey:@"PRETTY_NAME"] ?: @"";
  NSString *osVersion = [osRelease objectForKey:@"VERSION_ID"] ?: [osRelease objectForKey:@"VERSION"] ?: @"";
  if ([osName length] > 0 && [osVersion length] > 0) {
    [osField setStringValue:[NSString stringWithFormat:@"%@ %@", osName, osVersion]];
  } else if ([osName length] > 0) {
    [osField setStringValue:osName];
  } else {
    [osField setStringValue:@"GNU/Linux"];
  }

  [kernelField setStringValue:[self kernelInfo]];
  [x11Field setStringValue:[self x11VersionInfo]];

  NSString *product = nil;
  NSString *productVersion = nil;
  NSString *manufacturer = nil;
  NSString *processor = nil;

#ifdef __linux__
  if (![self isX86Architecture] && [self isDeviceTreeSystem]) {
    product = [self readTextFileTrimmingNulls:@"/sys/firmware/devicetree/base/model"];
    productVersion = product;
    NSString *compatible = [self readTextFileTrimmingNulls:@"/sys/firmware/devicetree/base/compatible"];
    processor = [self processorNameFromCompatibleString:compatible];
  } else {
    product = [self smbiosValueForLinux:@"product_name"
                              bsdSysctl:@"hw.smbios.product"
                                bsdKenv:@"smbios.system.product"];
    productVersion = [self smbiosValueForLinux:@"product_version"
                                    bsdSysctl:nil
                                      bsdKenv:nil];
    manufacturer = [self smbiosValueForLinux:@"sys_vendor"
                                   bsdSysctl:@"hw.smbios.maker"
                                     bsdKenv:@"smbios.system.maker"];
  }
#elif !defined(_WIN32)
  if (![self isX86Architecture]) {
    product = [self runCommand:@"sysctl" withArguments:@[@"-n", @"hw.model"]];
    productVersion = product;
    NSString *compatible = [self runCommand:@"sysctl" withArguments:@[@"-n", @"hw.compatible"]];
    processor = [self processorNameFromCompatibleString:compatible];
  } else {
    product = [self smbiosValueForLinux:nil
                              bsdSysctl:@"hw.smbios.product"
                                bsdKenv:@"smbios.system.product"];
    productVersion = product;
    manufacturer = [self smbiosValueForLinux:nil
                                   bsdSysctl:@"hw.smbios.maker"
                                     bsdKenv:@"smbios.system.maker"];
  }
#endif

  if (!processor) {
    processor = [self getProcessorInfo];
  }

  if (productVersion == nil) {
    productVersion = product;
  }

  if (product && [product hasPrefix:@"Raspberry Pi"]) {
    manufacturer = @"Raspberry Pi Ltd";
  }

  [osNameField setStringValue:productVersion ?: @"Unknown"];
  [osVersionField setStringValue:manufacturer ?: @""];
  [modelNumberField setStringValue:product ?: @""];
  [processorField setStringValue:processor ?: @"Unknown"];
  
  // Memory info
  unsigned long long mem = [[NSProcessInfo processInfo] physicalMemory];
  if (mem > 0) {
    [memoryField setStringValue:[NSString stringWithFormat:@"%llu MB", mem / (1024 * 1024)]];
  } else {
    [memoryField setStringValue:@"Unknown"];
  }
}

- (void)showAboutWindow:(id)sender
{
  if (!aboutWindow) {
    [self createAboutWindow];
  }
  [self updateSystemInfo];
  [aboutWindow makeKeyAndOrderFront:sender];
}

- (void)moreInfo:(id)sender
{
  if (systemProfilerPath)
    {
      [[NSWorkspace sharedWorkspace] launchApplication: systemProfilerPath];
    }
}

- (BOOL)windowShouldClose:(id)sender
{
  return YES;
}

- (void)windowWillClose:(NSNotification *)notification
{
  // The window will be released if releasedWhenClosed is YES; clear our ivar so we can recreate later.
  if ([notification object] == aboutWindow) {
    aboutWindow = nil;
  }
}

// Helpers

- (NSString *)runCommand:(NSString *)command withArguments:(NSArray *)args
{
  NSString *toolPath = GWPathOfTool(command);
  NSTask *task;
  NSPipe *pipe;

  if (toolPath == nil) {
    return nil;
  }
  task = [[NSTask alloc] init];
  [task setLaunchPath:toolPath];
  [task setArguments:args];
  pipe = [NSPipe pipe];
  [task setStandardOutput:pipe];
  [task setStandardError:[NSPipe pipe]]; // Silence errors

  @try {
    [task launch];
    NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    if ([task terminationStatus] == 0) {
      NSString *val = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
      return [val stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
  } @catch (NSException *e) {
    // Command might not exist
  } @finally {
    RELEASE(task);
  }
  return nil;
}

- (BOOL)isX86Architecture
{
#ifdef _WIN32
#if defined(__x86_64__) || defined(__i386__) || defined(_M_X64) || defined(_M_IX86)
  return YES;
#else
  return NO;
#endif
#else
  struct utsname name;
  if (uname(&name) != 0) {
    return NO;
  }

  NSString *machine = [NSString stringWithUTF8String:name.machine];
  if (!machine) {
    return NO;
  }

  return [machine hasPrefix:@"x86"] || [machine hasPrefix:@"i386"] || [machine hasPrefix:@"i486"] ||
         [machine hasPrefix:@"i586"] || [machine hasPrefix:@"i686"] || [machine hasPrefix:@"amd64"];
#endif
}

- (BOOL)isDeviceTreeSystem
{
  return [[NSFileManager defaultManager] fileExistsAtPath:@"/sys/firmware/devicetree/base"];
}

- (NSString *)readTextFileTrimmingNulls:(NSString *)path
{
  NSData *data = [NSData dataWithContentsOfFile:path];
  if (!data || [data length] == 0) {
    return nil;
  }

  NSString *value = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
  if (!value) {
    return nil;
  }

  value = [value stringByReplacingOccurrencesOfString:@"\0" withString:@""];
  value = [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  return [value length] > 0 ? value : nil;
}

- (NSString *)cpuInfoValueForKey:(NSString *)key
{
  if (!key || [key length] == 0) {
    return nil;
  }

  NSString *cpuinfo = [NSString stringWithContentsOfFile:@"/proc/cpuinfo"
                                                 encoding:NSUTF8StringEncoding
                                                    error:NULL];
  if (!cpuinfo) {
    return nil;
  }

  NSString *prefix = [key stringByAppendingString:@":"];
  NSArray *lines = [cpuinfo componentsSeparatedByString:@"\n"];
  for (NSString *line in lines) {
    if ([line hasPrefix:prefix]) {
      NSArray *parts = [line componentsSeparatedByString:@":"];
      if ([parts count] > 1) {
        NSString *value = [[parts objectAtIndex:1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [value length] > 0 ? value : nil;
      }
    }
  }

  return nil;
}

- (NSString *)vendorNameForCompatiblePrefix:(NSString *)prefix
{
  NSDictionary *map = @{
    @"brcm": @"Broadcom",
    @"qcom": @"Qualcomm",
    @"rockchip": @"Rockchip",
    @"amlogic": @"Amlogic"
  };
  return [map objectForKey:[prefix lowercaseString]];
}

- (NSString *)processorNameFromCompatibleString:(NSString *)compatible
{
  if (!compatible || [compatible length] == 0) {
    return nil;
  }

  NSCharacterSet *splitSet = [NSCharacterSet characterSetWithCharactersInString:@", \t\n"];
  NSArray *tokens = [compatible componentsSeparatedByCharactersInSet:splitSet];

  NSArray *preferredPrefixes = @[@"brcm", @"qcom", @"rockchip", @"amlogic"];
  for (NSString *prefix in preferredPrefixes) {
    NSString *needle = [prefix stringByAppendingString:@","];
    NSRange range = [compatible rangeOfString:needle options:NSCaseInsensitiveSearch];
    if (range.location != NSNotFound) {
      NSString *tail = [compatible substringFromIndex:(range.location + range.length)];
      NSArray *tailParts = [tail componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
      if ([tailParts count] > 0) {
        NSString *soc = [[tailParts objectAtIndex:0] uppercaseString];
        NSString *vendor = [self vendorNameForCompatiblePrefix:prefix];
        if (vendor && [soc length] > 0) {
          return [NSString stringWithFormat:@"%@ %@", vendor, soc];
        }
      }
    }
  }

  for (NSString *token in tokens) {
    if ([token length] == 0) {
      continue;
    }
    NSRange commaRange = [token rangeOfString:@","];
    if (commaRange.location == NSNotFound) {
      continue;
    }

    NSString *prefix = [token substringToIndex:commaRange.location];
    NSString *soc = [[token substringFromIndex:(commaRange.location + 1)] uppercaseString];
    NSString *vendor = [self vendorNameForCompatiblePrefix:prefix];
    if (vendor && [soc length] > 0) {
      return [NSString stringWithFormat:@"%@ %@", vendor, soc];
    }
  }

  return nil;
}

- (NSDictionary *)parseOSRelease 
{
  NSMutableDictionary *dict = [NSMutableDictionary dictionary];
  NSString *content = [NSString stringWithContentsOfFile:@"/etc/os-release" encoding:NSUTF8StringEncoding error:NULL];
  if (content) {
    NSArray *lines = [content componentsSeparatedByString:@"\n"];
    for (NSString *line in lines) {
      if ([line containsString:@"="]) {
        NSArray *parts = [line componentsSeparatedByString:@"="];
        if ([parts count] >= 2) {
          NSString *key = [parts objectAtIndex:0];
          NSString *value = [[parts subarrayWithRange:NSMakeRange(1, [parts count] - 1)] componentsJoinedByString:@"="];
          value = [value stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\"'"]];
          [dict setObject:value forKey:key];
        }
      }
    }
  }
  return dict;
}

- (NSString *)smbiosValueForLinux:(NSString *)linuxFile 
                        bsdSysctl:(NSString *)bsdSysctl 
                          bsdKenv:(NSString *)bsdKenv 
{
#ifdef __linux__
  if (linuxFile) {
    NSString *path = [@"/sys/class/dmi/id/" stringByAppendingString:linuxFile];
    NSString *val = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
    if (val) {
      val = [val stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
      if ([val length] > 0) return val;
    }
  }
#elif !defined(_WIN32)
  NSString *val = nil;
  // Try kenv first as it's often more descriptive on some BSDs
  if (bsdKenv) {
    val = [self runCommand:@"kenv" withArguments:@[@"-q", bsdKenv]];
    if (val && [val length] > 0) return val;
  }
  // Fallback to sysctl
  if (bsdSysctl) {
    val = [self runCommand:@"sysctl" withArguments:@[@"-n", bsdSysctl]];
    if (val && [val length] > 0) return val;
  }
#endif
  return nil;
}

- (NSString *)kernelInfo 
{
#ifdef _WIN32
  return [NSString stringWithFormat:@"Windows %@",
          [[NSProcessInfo processInfo] operatingSystemVersionString]];
#else
  struct utsname name;
  if (uname(&name) == 0) {
    return [NSString stringWithFormat:@"%s %s", name.sysname, name.release];
  }
  return @"Unknown";
#endif
}

- (NSString *)x11VersionInfo 
{
#ifdef _WIN32
  return @"Win32";
#else
  NSString *sessionType = [[[NSProcessInfo processInfo] environment] objectForKey:@"XDG_SESSION_TYPE"];
  if ([sessionType isEqualToString:@"wayland"])
    {
      return @"Wayland";
    }
  Display *dpy = XOpenDisplay(NULL);
  if (!dpy) return sessionType ?: @"Unknown";
  const char *vendor = XServerVendor(dpy);
  int release = XVendorRelease(dpy);
  XCloseDisplay(dpy);
  
  NSString *vendorStr = [NSString stringWithUTF8String:vendor];
  NSString *displayName = nil;
  if ([vendorStr rangeOfString:@"X.Org"].location != NSNotFound ||
      [vendorStr rangeOfString:@"The X.Org Foundation"].location != NSNotFound ||
      [vendorStr rangeOfString:@"X.Org Foundation"].location != NSNotFound)
    {
      displayName = @"X.Org";
    }
  else if ([vendorStr rangeOfString:@"XLibre"].location != NSNotFound)
    {
      displayName = @"XLibre";
    }
  if (displayName)
    {
      return [NSString stringWithFormat:@"%@ %d", displayName, release];
    }
  return [NSString stringWithFormat:@"%@ %d", vendorStr, release];
#endif
}

- (NSString *)getProcessorInfo
{
#ifdef __linux__
  NSString *cpuinfo = [NSString stringWithContentsOfFile:@"/proc/cpuinfo" encoding:NSUTF8StringEncoding error:NULL];
  if (cpuinfo) {
    NSArray *lines = [cpuinfo componentsSeparatedByString:@"\n"];
    for (NSString *line in lines) {
      if ([line rangeOfString:@"model name"].location != NSNotFound) {
        NSArray *parts = [line componentsSeparatedByString:@":"];
        if ([parts count] > 1) {
          return [[parts objectAtIndex:1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        }
      }
    }
  }
#elif defined(_WIN32)
  NSString *val = [[[NSProcessInfo processInfo] environment] objectForKey:@"PROCESSOR_IDENTIFIER"];
  if (val && [val length] > 0) return val;
#else
  NSString *val = [self runCommand:@"sysctl" withArguments:@[@"-n", @"hw.model"]];
  if (val) return val;
#endif
  return @"Unknown";
}

@end
