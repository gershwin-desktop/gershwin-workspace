/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The only file that includes Xlib (S-PLAT-001).  Written from the EWMH
 * 1.5 and ICCCM 2.0 specifications and the Xlib, RandR and SHAPE manuals.
 * Without X11 the second implementation at the end answers "none"
 * everywhere (S-PLAT-801). */

#import "GWWindowServer.h"

#import <AppKit/AppKit.h>

@implementation GWClientWindow

- (instancetype)initWithID:(GWWindowID)windowID
                     title:(NSString *)title
                     class:(NSString *)windowClass
                  instance:(NSString *)instance
                       pid:(int)pid
                    hidden:(BOOL)hidden
              skipsTaskbar:(BOOL)skipsTaskbar
                    mapped:(BOOL)mapped
{
  self = [super init];
  if (self != nil) {
    _windowID = windowID;
    _title = [title copy];
    _windowClass = [windowClass copy];
    _windowInstance = [instance copy];
    _pid = pid;
    _hidden = hidden;
    _skipsTaskbar = skipsTaskbar;
    _mapped = mapped;
  }
  return self;
}

- (NSString *)description
{
  return [NSString stringWithFormat:@"<window 0x%lx %@.%@ pid %d \"%@\">", _windowID,
                                    _windowInstance, _windowClass, _pid, _title];
}

@end

#if defined(GW_HAVE_X11) && !defined(_WIN32)

#import <GNUstepGUI/GSDisplayServer.h>

#include <X11/XKBlib.h>
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/extensions/Xrandr.h>
#include <X11/extensions/shape.h>
#include <X11/keysym.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

/* S-PLAT-003.  The error handler is process-wide, so it is installed only
 * around the calls of one trapped section and passes on errors of every
 * other connection, the toolkit's included. */
static NSRecursiveLock *trapLock;
static Display *trappedDisplay;
static XErrorHandler previousHandler;
/* Set when the trapped section was refused for access, which is how the
 * server says another client holds a key grab (S-PLAT-405). */
static BOOL trapSawBadAccess;

static int trapHandler(Display *display, XErrorEvent *event)
{
  if (display == trappedDisplay) {
    if (event->error_code == BadAccess) {
      trapSawBadAccess = YES;
    }
    if (event->error_code != BadWindow && event->error_code != BadMatch &&
        event->error_code != BadDrawable) {
      NSLog(@"GWWindowServer: X error %d (request %d) on %s", event->error_code,
            event->request_code, DisplayString(display));
    }
    return 0;
  }
  return previousHandler != NULL ? previousHandler(display, event) : 0;
}

static XIOErrorHandler previousIOHandler;

static int ioErrorHandler(Display *display)
{
  NSLog(@"GWWindowServer: the connection to %s broke (the X server went away or closed it)",
        DisplayString(display));
  if (previousIOHandler != NULL) {
    return previousIOHandler(display);
  }
  exit(1);
}

/* Theme-wide, so shared by every connection (S-PLAT-204). */
static GWFrameExtents lastFramedExtents;
static BOOL haveLastFramedExtents;

@implementation GWWindowServer {
  Display *_display;
  BOOL _ownsDisplay;
  NSMutableDictionary *_atoms;            /* name -> atom */
  NSMutableDictionary *_atomNames;        /* atom -> name */
  NSMutableDictionary *_inputRects;       /* window -> NSValue rect */
  NSMutableDictionary *_propertyHandlers; /* window -> block */
  NSFileHandle *_socket;
  NSMutableArray *_grabs; /* @[keycode, modifiers] */
  void (^_keyHandler)(NSString *keyName, GWKeyModifiers modifiers);
}

+ (void)initialize
{
  if (self == [GWWindowServer class]) {
    trapLock = [[NSRecursiveLock alloc] init];
  }
}

+ (GWWindowServer *)sharedServer
{
  static GWWindowServer *shared;

  @synchronized(self) {
    if (shared == nil) {
      shared = [[GWWindowServer alloc] initWithToolkitDisplay];
    }
  }
  return shared;
}

- (instancetype)initWithToolkitDisplay
{
  GSDisplayServer *server = NSApp != nil ? GSCurrentServer() : nil;
  Class x11Server = NSClassFromString(@"XGServer");

  /* S-PLAT-006: the toolkit's device is an X display only on its X11 back
   * end; other back ends hand out something else entirely. */
  if (server != nil && x11Server != Nil && [server isKindOfClass:x11Server]) {
    self = [super init];
    if (self != nil) {
      _display = (Display *)[server serverDevice];
      [self setUp];
    }
    return self;
  }
  return [self initWithDisplayName:nil];
}

- (instancetype)initWithDisplayName:(NSString *)displayName
{
  self = [super init];
  if (self != nil) {
    _display = XOpenDisplay(displayName != nil ? [displayName UTF8String] : NULL);
    _ownsDisplay = (_display != NULL);
    if (_ownsDisplay) {
      @synchronized([GWWindowServer class]) {
        if (previousIOHandler == NULL) {
          previousIOHandler = XSetIOErrorHandler(ioErrorHandler);
        }
      }
    }
    [self setUp];
  }
  return self;
}

- (void)setUp
{
  _atoms = [[NSMutableDictionary alloc] init];
  _atomNames = [[NSMutableDictionary alloc] init];
  _inputRects = [[NSMutableDictionary alloc] init];
  _propertyHandlers = [[NSMutableDictionary alloc] init];
}

- (void)dealloc
{
  [self close];
}

- (void)close
{
  /* Only the one observation -startWatchingSocket made, and only if it made
   * it.  The Dock reads client windows on a worker thread with a
   * connection of its own, closed there; the catch-all -removeObserver:
   * retains and autoreleases every observer in the process on the calling
   * thread, so that thread could end up freeing a window the main thread
   * is still drawing, and the application crashed. */
  if (_socket != nil) {
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSFileHandleDataAvailableNotification
                                                  object:_socket];
  }
  _socket = nil;
  _keyHandler = nil;
  [_grabs removeAllObjects];
  [_propertyHandlers removeAllObjects];
  if (_ownsDisplay && _display != NULL) {
    XCloseDisplay(_display);
  }
  _display = NULL;
  _ownsDisplay = NO;
}

- (BOOL)connected
{
  return _display != NULL;
}

- (GWWindowID)rootWindow
{
  return _display != NULL ? DefaultRootWindow(_display) : 0;
}

- (GWWindowID)windowIDForWindow:(NSWindow *)window
{
  GSDisplayServer *server = NSApp != nil ? GSCurrentServer() : nil;
  Class x11Server = NSClassFromString(@"XGServer");

  if (window == nil || server == nil || x11Server == Nil || ![server isKindOfClass:x11Server]) {
    return 0;
  }
  return (GWWindowID)(uintptr_t)[server windowDevice:(int)[window windowNumber]];
}

#pragma mark Atoms, errors, properties

- (Atom)atom:(NSString *)name
{
  NSNumber *known = [_atoms objectForKey:name];
  Atom atom;

  if (known != nil) {
    return (Atom)[known unsignedLongValue];
  }
  atom = XInternAtom(_display, [name UTF8String], False);
  [_atoms setObject:@(atom) forKey:name];
  [_atomNames setObject:name forKey:@(atom)];
  return atom;
}

- (NSString *)nameOfAtom:(Atom)atom
{
  NSString *name = [_atomNames objectForKey:@(atom)];
  char *raw;

  if (name != nil || atom == None) {
    return name;
  }
  [self beginTrap];
  raw = XGetAtomName(_display, atom);
  [self endTrap];
  if (raw == NULL) {
    return nil;
  }
  name = [NSString stringWithUTF8String:raw];
  XFree(raw);
  [_atomNames setObject:name forKey:@(atom)];
  [_atoms setObject:@(atom) forKey:name];
  return name;
}

- (void)beginTrap
{
  [trapLock lock];
  XSync(_display, False);
  trappedDisplay = _display;
  previousHandler = XSetErrorHandler(trapHandler);
}

- (void)endTrap
{
  /* The sync makes the server answer for the trapped requests while the
   * handler is still ours. */
  XSync(_display, False);
  XSetErrorHandler(previousHandler);
  trappedDisplay = NULL;
  previousHandler = NULL;
  [trapLock unlock];
}

- (unsigned char *)rawProperty:(NSString *)name
                        window:(Window)window
                          type:(Atom)type
                        format:(int *)format
                         count:(unsigned long *)count
{
  Atom actualType = None;
  unsigned long remaining = 0;
  unsigned char *data = NULL;
  int status;

  *count = 0;
  if (_display == NULL || window == 0) {
    return NULL;
  }
  [self beginTrap];
  status = XGetWindowProperty(_display, window, [self atom:name], 0, 0x100000, False, type,
                              &actualType, format, count, &remaining, &data);
  [self endTrap];
  if (status != Success || actualType == None) {
    if (data != NULL) {
      XFree(data);
    }
    *count = 0;
    return NULL;
  }
  return data;
}

- (NSArray *)longsOfProperty:(NSString *)name window:(GWWindowID)window
{
  int format = 0;
  unsigned long count = 0;
  unsigned char *data = [self rawProperty:name
                                   window:window
                                     type:AnyPropertyType
                                   format:&format
                                    count:&count];
  NSMutableArray *values;
  unsigned long i;

  if (data == NULL) {
    return nil;
  }
  values = [NSMutableArray arrayWithCapacity:count];
  if (format == 32) {
    /* Xlib hands 32-bit property data out as longs, whatever their size. */
    for (i = 0; i < count; i++) {
      [values addObject:@(((long *)data)[i])];
    }
  }
  XFree(data);
  return format == 32 ? values : nil;
}

- (BOOL)setLongs:(const long *)values
           count:(NSUInteger)count
            type:(NSString *)type
        property:(NSString *)name
          window:(GWWindowID)window
{
  if (_display == NULL || window == 0) {
    return NO;
  }
  [self beginTrap];
  XChangeProperty(_display, window, [self atom:name], [self atom:type], 32, PropModeReplace,
                  (const unsigned char *)values, (int)count);
  [self endTrap];
  return YES;
}

- (NSString *)stringOfProperty:(NSString *)name window:(GWWindowID)window
{
  int format = 0;
  unsigned long count = 0;
  unsigned char *data = [self rawProperty:name
                                   window:window
                                     type:AnyPropertyType
                                   format:&format
                                    count:&count];
  NSString *value = nil;

  if (data == NULL) {
    return nil;
  }
  if (format == 8) {
    value = [[NSString alloc] initWithBytes:data length:count encoding:NSUTF8StringEncoding];
    if (value == nil) {
      value = [[NSString alloc] initWithBytes:data length:count encoding:NSISOLatin1StringEncoding];
    }
  }
  XFree(data);
  return value;
}

- (BOOL)setString:(NSString *)value property:(NSString *)name window:(GWWindowID)window
{
  const char *bytes = [value UTF8String];

  if (_display == NULL || window == 0 || bytes == NULL) {
    return NO;
  }
  [self beginTrap];
  XChangeProperty(_display, window, [self atom:name], [self atom:@"UTF8_STRING"], 8,
                  PropModeReplace, (const unsigned char *)bytes, (int)strlen(bytes));
  [self endTrap];
  return YES;
}

- (void)deleteProperty:(NSString *)name window:(GWWindowID)window
{
  if (_display == NULL || window == 0) {
    return;
  }
  [self beginTrap];
  XDeleteProperty(_display, window, [self atom:name]);
  [self endTrap];
}

- (NSArray *)atomNamesOfProperty:(NSString *)name window:(GWWindowID)window
{
  NSMutableArray *names = [NSMutableArray array];

  for (NSNumber *value in [self longsOfProperty:name window:window]) {
    NSString *atomName = [self nameOfAtom:(Atom)[value unsignedLongValue]];
    if (atomName != nil) {
      [names addObject:atomName];
    }
  }
  return names;
}

- (void)synchronize
{
  if (_display != NULL) {
    XSync(_display, False);
  }
}

#pragma mark Events (S-PLAT-005)

- (void)drainEvents
{
  if (_display == NULL) {
    return;
  }
  while (XPending(_display) > 0) {
    XEvent event;
    XNextEvent(_display, &event);
    if (event.type == KeyPress) {
      [self deliverKeyPress:&event.xkey];
    }
    else if (event.type == PropertyNotify) {
      void (^handler)(GWWindowID, NSString *) =
          [_propertyHandlers objectForKey:@(event.xproperty.window)];
      if (handler != nil) {
        handler(event.xproperty.window, [self nameOfAtom:event.xproperty.atom]);
      }
    }
  }
}

- (void)watchPropertiesOfWindow:(GWWindowID)window handler:(void (^)(GWWindowID, NSString *))handler
{
  /* The toolkit reads its own connection; events taken from it here would
   * be lost to it. */
  if (_display == NULL || !_ownsDisplay || window == 0) {
    return;
  }
  [_propertyHandlers setObject:[handler copy] forKey:@(window)];
  [self beginTrap];
  XSelectInput(_display, window, PropertyChangeMask);
  [self endTrap];
  [self startWatchingSocket];
}

/* The run loop calls -socketReadable: when the connection has events, in
 * the modes in which a modal panel or a tracking loop still runs. */
- (void)startWatchingSocket
{
  NSArray *modes;

  if (_socket == nil) {
    _socket = [[NSFileHandle alloc] initWithFileDescriptor:ConnectionNumber(_display)
                                            closeOnDealloc:NO];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(socketReadable:)
                                                 name:NSFileHandleDataAvailableNotification
                                               object:_socket];
    modes = @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ];
    [_socket waitForDataInBackgroundAndNotifyForModes:modes];
  }
}

- (void)socketReadable:(NSNotification *)notification
{
  NSArray *modes = @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ];

  [self drainEvents];
  [_socket waitForDataInBackgroundAndNotifyForModes:modes];
}

#pragma mark Screen

- (NSSize)rootSize
{
  Window root;
  int x, y;
  unsigned int width = 0, height = 0, border, depth;

  if (_display == NULL) {
    return NSZeroSize;
  }
  if (!XGetGeometry(_display, DefaultRootWindow(_display), &root, &x, &y, &width, &height, &border,
                    &depth)) {
    return NSZeroSize;
  }
  return NSMakeSize(width, height);
}

- (NSArray *)monitorRectsWithPrimaryIndex:(NSInteger *)primaryIndex
{
  NSMutableArray *rects = [NSMutableArray array];
  int eventBase, errorBase;
  Window root;
  XRRScreenResources *resources;
  RROutput primary;
  NSSize rootSize;
  int i;

  if (primaryIndex != NULL) {
    *primaryIndex = -1;
  }
  if (_display == NULL || !XRRQueryExtension(_display, &eventBase, &errorBase)) {
    return rects;
  }
  root = DefaultRootWindow(_display);
  rootSize = [self rootSize];
  [self beginTrap];
  resources = XRRGetScreenResourcesCurrent(_display, root);
  primary = XRRGetOutputPrimary(_display, root);
  for (i = 0; resources != NULL && i < resources->noutput; i++) {
    XRROutputInfo *output = XRRGetOutputInfo(_display, resources, resources->outputs[i]);
    XRRCrtcInfo *crtc = NULL;

    if (output != NULL && output->connection == RR_Connected && output->crtc != None) {
      crtc = XRRGetCrtcInfo(_display, resources, output->crtc);
    }
    /* Lit means a mode on a crtc that shows part of the root; a connected
     * output that is switched off has none. */
    if (crtc != NULL) {
      NSRect shown = GWMonitorRectOnRoot(NSMakeRect(crtc->x, crtc->y, crtc->width, crtc->height),
                                         rootSize);

      if (!NSIsEmptyRect(shown)) {
        if (resources->outputs[i] == primary && primaryIndex != NULL) {
          *primaryIndex = (NSInteger)[rects count];
        }
        [rects addObject:[NSValue valueWithRect:shown]];
      }
    }
    if (crtc != NULL) {
      XRRFreeCrtcInfo(crtc);
    }
    if (output != NULL) {
      XRRFreeOutputInfo(output);
    }
  }
  if (resources != NULL) {
    XRRFreeScreenResources(resources);
  }
  [self endTrap];
  return rects;
}

- (BOOL)hasCompositingManager
{
  NSString *selection;
  Window owner;

  if (_display == NULL) {
    return NO;
  }
  selection = [NSString stringWithFormat:@"_NET_WM_CM_S%d", DefaultScreen(_display)];
  owner = XGetSelectionOwner(_display, [self atom:selection]);
  return owner != None;
}

#pragma mark Messages (S-PLAT-004)

- (BOOL)sendMessage:(NSString *)type
          forWindow:(GWWindowID)window
             values:(const long *)values
              count:(NSUInteger)count
             toRoot:(BOOL)toRoot
{
  XEvent event;
  NSUInteger i;
  Window target;
  long mask;

  if (_display == NULL || type == nil || count > 5) {
    return NO;
  }
  memset(&event, 0, sizeof(event));
  event.xclient.type = ClientMessage;
  event.xclient.display = _display;
  event.xclient.window = window;
  event.xclient.message_type = [self atom:type];
  event.xclient.format = 32;
  for (i = 0; i < count; i++) {
    event.xclient.data.l[i] = values[i];
  }
  target = toRoot ? DefaultRootWindow(_display) : window;
  mask = toRoot ? (SubstructureRedirectMask | SubstructureNotifyMask) : NoEventMask;
  [self beginTrap];
  XSendEvent(_display, target, False, mask, &event);
  [self endTrap];
  return YES;
}

/* EWMH source indication for requests from ordinary applications. */
static const long sourceApplication = 1;

#pragma mark Window types (S-PLAT-101, S-PLAT-102, S-PLAT-105)

- (BOOL)setStates:(NSArray *)states forWindow:(GWWindowID)window
{
  long values[8];
  NSUInteger count = 0;

  for (NSString *state in states) {
    if (count < 8) {
      values[count++] = (long)[self atom:[@"_NET_WM_STATE_" stringByAppendingString:state]];
    }
  }
  return [self setLongs:values count:count type:@"ATOM" property:@"_NET_WM_STATE" window:window];
}

- (BOOL)setType:(GWWindowType)type forWindow:(GWWindowID)window
{
  long value;
  long allDesktops = 0xFFFFFFFF;
  NSArray *states;

  if (_display == NULL || window == 0) {
    return NO;
  }
  switch (type) {
    case GWWindowTypeNormal:
      return YES;
    case GWWindowTypeDesktop:
      value = (long)[self atom:@"_NET_WM_WINDOW_TYPE_DESKTOP"];
      states = @[ @"BELOW", @"STICKY" ];
      break;
    case GWWindowTypeDock:
      /* Not ABOVE: the dock layer is right already, and ABOVE competes with
       * menus and tooltips. */
      value = (long)[self atom:@"_NET_WM_WINDOW_TYPE_DOCK"];
      states = @[ @"SKIP_TASKBAR", @"SKIP_PAGER", @"STICKY" ];
      break;
    case GWWindowTypeOverlay: {
      /* A window the window manager does not manage gets no frame and no
       * drop shadow; a shadow would outline the whole rectangle of a
       * shaped overlay, not the pictures in it.  Only takes effect for a
       * window that is not mapped yet. */
      XSetWindowAttributes attributes;
      attributes.override_redirect = True;
      [self beginTrap];
      XChangeWindowAttributes(_display, window, CWOverrideRedirect, &attributes);
      [self endTrap];
      return YES;
    }
    default:
      return NO;
  }
  [self setLongs:&value count:1 type:@"ATOM" property:@"_NET_WM_WINDOW_TYPE" window:window];
  [self setStates:states forWindow:window];
  return [self setLongs:&allDesktops
                  count:1
                   type:@"CARDINAL"
               property:@"_NET_WM_DESKTOP"
                 window:window];
}

- (BOOL)setPid:(int)pid forWindow:(GWWindowID)window
{
  long value = pid;

  return [self setLongs:&value count:1 type:@"CARDINAL" property:@"_NET_WM_PID" window:window];
}

- (BOOL)setInputRect:(NSRect)rect forWindow:(GWWindowID)window
{
  NSRect rounded = GWRoundRectOutward(rect);
  NSValue *known = [_inputRects objectForKey:@(window)];
  XRectangle area;

  if (_display == NULL || window == 0) {
    return NO;
  }
  if (known != nil && NSEqualRects([known rectValue], rounded)) {
    return YES;
  }
  [self beginTrap];
  if (NSIsEmptyRect(rounded)) {
    XShapeCombineMask(_display, window, ShapeInput, 0, 0, None, ShapeSet);
  }
  else {
    area.x = (short)NSMinX(rounded);
    area.y = (short)NSMinY(rounded);
    area.width = (unsigned short)NSWidth(rounded);
    area.height = (unsigned short)NSHeight(rounded);
    XShapeCombineRectangles(_display, window, ShapeInput, 0, 0, &area, 1, ShapeSet, Unsorted);
  }
  [self endTrap];
  [_inputRects setObject:[NSValue valueWithRect:rounded] forKey:@(window)];
  return YES;
}

- (BOOL)setVisibleRect:(NSRect)rect forWindow:(GWWindowID)window
{
  NSRect rounded = GWRoundRectOutward(rect);
  XRectangle area;

  if (_display == NULL || window == 0) {
    return NO;
  }
  [self beginTrap];
  if (NSIsEmptyRect(rounded)) {
    XShapeCombineMask(_display, window, ShapeBounding, 0, 0, None, ShapeSet);
  }
  else {
    area.x = (short)NSMinX(rounded);
    area.y = (short)NSMinY(rounded);
    area.width = (unsigned short)NSWidth(rounded);
    area.height = (unsigned short)NSHeight(rounded);
    XShapeCombineRectangles(_display, window, ShapeBounding, 0, 0, &area, 1, ShapeSet, Unsorted);
  }
  [self endTrap];
  return YES;
}

- (BOOL)setShapeRects:(NSArray *)rects forWindow:(GWWindowID)window
{
  NSUInteger count = [rects count];
  XRectangle *areas;

  if (_display == NULL || window == 0) {
    return NO;
  }
  areas = calloc(count > 0 ? count : 1, sizeof(XRectangle));
  for (NSUInteger i = 0; i < count; i++) {
    NSRect rounded = GWRoundRectOutward([[rects objectAtIndex:i] rectValue]);
    areas[i].x = (short)NSMinX(rounded);
    areas[i].y = (short)NSMinY(rounded);
    areas[i].width = (unsigned short)NSWidth(rounded);
    areas[i].height = (unsigned short)NSHeight(rounded);
  }
  [self beginTrap];
  XShapeCombineRectangles(_display, window, ShapeBounding, 0, 0, areas, (int)count, ShapeSet,
                          Unsorted);
  /* An empty input region: clicks go to the windows below. */
  XShapeCombineRectangles(_display, window, ShapeInput, 0, 0, NULL, 0, ShapeSet, Unsorted);
  [self endTrap];
  free(areas);
  return YES;
}

- (BOOL)reserveRect:(NSRect)barRect atEdge:(GWScreenEdge)edge forWindow:(GWWindowID)window
{
  long strut[12];

  if (_display == NULL || window == 0) {
    return NO;
  }
  GWStrutForBar(barRect, [self rootSize], edge, strut);
  [self setLongs:strut count:4 type:@"CARDINAL" property:@"_NET_WM_STRUT" window:window];
  return [self setLongs:strut
                  count:12
                   type:@"CARDINAL"
               property:@"_NET_WM_STRUT_PARTIAL"
                 window:window];
}

#pragma mark Work area and frames (S-PLAT-203 to S-PLAT-205)

- (BOOL)getWorkArea:(NSRect *)area
{
  Window root = [self rootWindow];
  NSArray *values = [self longsOfProperty:@"_NET_WORKAREA" window:root];
  NSArray *current = [self longsOfProperty:@"_NET_CURRENT_DESKTOP" window:root];
  NSUInteger desktop = [current count] > 0 ? [[current objectAtIndex:0] unsignedIntegerValue] : 0;

  if ([values count] < 4) {
    return NO;
  }
  if ((desktop + 1) * 4 > [values count]) {
    desktop = 0;
  }
  if (area != NULL) {
    *area = NSMakeRect([[values objectAtIndex:(desktop * 4)] doubleValue],
                       [[values objectAtIndex:(desktop * 4) + 1] doubleValue],
                       [[values objectAtIndex:(desktop * 4) + 2] doubleValue],
                       [[values objectAtIndex:(desktop * 4) + 3] doubleValue]);
  }
  return YES;
}

- (BOOL)liveFrameExtents:(GWFrameExtents *)extents ofWindow:(GWWindowID)window
{
  NSArray *values = [self longsOfProperty:@"_NET_FRAME_EXTENTS" window:window];

  /* A zero top is a window manager that has not framed the window yet. */
  if ([values count] < 4 || [[values objectAtIndex:2] longValue] <= 0) {
    return NO;
  }
  extents->left = [[values objectAtIndex:0] longValue];
  extents->right = [[values objectAtIndex:1] longValue];
  extents->top = [[values objectAtIndex:2] longValue];
  extents->bottom = [[values objectAtIndex:3] longValue];
  return YES;
}

- (BOOL)getFrameExtents:(GWFrameExtents *)extents
               ofWindow:(GWWindowID)window
               attempts:(NSUInteger)attempts
{
  GWFrameExtents found;
  NSUInteger i;

  for (i = 0; _display != NULL && i < MAX(attempts, 1); i++) {
    if (i > 0) {
      usleep(20000);
    }
    if ([self liveFrameExtents:&found ofWindow:window]) {
      @synchronized([GWWindowServer class]) {
        lastFramedExtents = found;
        haveLastFramedExtents = YES;
      }
      if (extents != NULL) {
        *extents = found;
      }
      return YES;
    }
  }
  /* The extents change only with the theme, so the last framed window's
   * are right for a window the window manager is slow to frame. */
  @synchronized([GWWindowServer class]) {
    if (haveLastFramedExtents && extents != NULL) {
      *extents = lastFramedExtents;
    }
    return haveLastFramedExtents;
  }
}

- (BOOL)getContentRect:(NSRect *)rect ofWindow:(GWWindowID)window
{
  XWindowAttributes attributes;
  GWFrameExtents extents;
  Window child;
  int x = 0, y = 0;
  Status status;

  if (_display == NULL || window == 0) {
    return NO;
  }
  [self beginTrap];
  status = XGetWindowAttributes(_display, window, &attributes);
  if (status) {
    XTranslateCoordinates(_display, window, DefaultRootWindow(_display), 0, 0, &x, &y, &child);
  }
  [self endTrap];
  /* A ghost that was never mapped or one caught mid-framing sits at a
   * bogus place and would poison the saved geometry. */
  if (!status || attributes.map_state != IsViewable ||
      ![self liveFrameExtents:&extents ofWindow:window]) {
    return NO;
  }
  if (rect != NULL) {
    *rect = NSMakeRect(x, y, attributes.width, attributes.height);
  }
  return YES;
}

- (BOOL)getRootRect:(NSRect *)rect ofWindow:(GWWindowID)window
{
  XWindowAttributes attributes;
  Window child;
  int x = 0, y = 0;
  Status status;

  if (_display == NULL || window == 0) {
    return NO;
  }
  [self beginTrap];
  status = XGetWindowAttributes(_display, window, &attributes);
  if (status && attributes.map_state == IsViewable) {
    XTranslateCoordinates(_display, window, DefaultRootWindow(_display), 0, 0, &x, &y, &child);
  }
  [self endTrap];
  /* A window not shown yet has no place on the screen: a program asks for
   * a panel before it maps its window, and that window waits at 0,0. */
  if (!status || attributes.map_state != IsViewable) {
    return NO;
  }
  if (rect != NULL) {
    *rect = NSMakeRect(x, y, attributes.width, attributes.height);
  }
  return YES;
}

#pragma mark Activation, full screen, hiding (S-PLAT-301 to S-PLAT-307)

- (BOOL)activateWindow:(GWWindowID)window
{
  long values[3] = { sourceApplication, CurrentTime, 0 };

  if (window == 0) {
    return NO;
  }
  return [self sendMessage:@"_NET_ACTIVE_WINDOW" forWindow:window values:values count:3 toRoot:YES];
}

/* The parent of window, 0 at the root or when window is gone. */
- (Window)parentOfWindow:(Window)window
{
  Window root = 0, parent = 0, *children = NULL;
  unsigned int count = 0;

  [self beginTrap];
  Status status = XQueryTree(_display, window, &root, &parent, &children, &count);
  [self endTrap];
  if (children != NULL) {
    XFree(children);
  }
  return status != 0 && parent != root ? parent : 0;
}

- (BOOL)inputFocusIsInWindow:(GWWindowID)window
{
  Window focus = 0;
  int revert = 0;

  if (_display == NULL || window == 0) {
    return NO;
  }
  XGetInputFocus(_display, &focus, &revert);
  if (focus == None || focus == PointerRoot) {
    return NO;
  }
  /* The focus on a window inside it, or on a frame around it: the window
   * manager may focus the frame of a window it was asked to activate. */
  for (Window inner = focus; inner != 0; inner = [self parentOfWindow:inner]) {
    if (inner == window) {
      return YES;
    }
  }
  for (Window outer = [self parentOfWindow:window]; outer != 0;
       outer = [self parentOfWindow:outer]) {
    if (outer == focus) {
      return YES;
    }
  }
  return NO;
}

- (BOOL)activateApplicationWithPid:(int)pid
{
  long values[2] = { pid, sourceApplication };

  if (_applicationActivationMessage == nil || pid <= 0) {
    return NO;
  }
  return [self sendMessage:_applicationActivationMessage
                 forWindow:[self rootWindow]
                    values:values
                     count:2
                    toRoot:YES];
}

- (BOOL)activateApplicationWithPid:(int)pid startedProcesses:(NSSet *)started
{
  for (GWClientWindow *window in [self clientWindowsForTaskbar:NO]) {
    if ((window.pid == pid || [started containsObject:@(window.pid)]) &&
        [self activateWindow:window.windowID]) {
      return YES;
    }
  }
  return [self activateApplicationWithPid:pid];
}

- (BOOL)setFullScreen:(BOOL)fullScreen forWindow:(GWWindowID)window
{
  long values[4];

  if (_display == NULL || window == 0) {
    return NO;
  }
  /* The application never moves or resizes the window itself, or the
   * title bar, menu bar and Dock stay on top of it. */
  values[0] = fullScreen ? 1 : 0; /* _NET_WM_STATE_ADD or _REMOVE */
  values[1] = (long)[self atom:@"_NET_WM_STATE_FULLSCREEN"];
  values[2] = 0;
  values[3] = sourceApplication;
  return [self sendMessage:@"_NET_WM_STATE" forWindow:window values:values count:4 toRoot:YES];
}

- (BOOL)isFullScreen:(GWWindowID)window
{
  return [[self atomNamesOfProperty:@"_NET_WM_STATE"
                             window:window] containsObject:@"_NET_WM_STATE_FULLSCREEN"];
}

- (BOOL)minimizeWindow:(GWWindowID)window
{
  Status status;

  if (_display == NULL || window == 0) {
    return NO;
  }
  [self beginTrap];
  status = XIconifyWindow(_display, window, DefaultScreen(_display));
  [self endTrap];
  return status != 0;
}

- (BOOL)restoreWindow:(GWWindowID)window
{
  if (_display == NULL || window == 0) {
    return NO;
  }
  [self beginTrap];
  XMapWindow(_display, window);
  XFlush(_display);
  [self endTrap];
  return YES;
}

- (BOOL)closeWindow:(GWWindowID)window
{
  long values[2];

  if (_display == NULL || window == 0) {
    return NO;
  }
  if ([[self atomNamesOfProperty:@"WM_PROTOCOLS"
                          window:window] containsObject:@"WM_DELETE_WINDOW"]) {
    values[0] = (long)[self atom:@"WM_DELETE_WINDOW"];
    values[1] = CurrentTime;
    return [self sendMessage:@"WM_PROTOCOLS" forWindow:window values:values count:2 toRoot:NO];
  }
  values[0] = CurrentTime;
  values[1] = sourceApplication;
  return [self sendMessage:@"_NET_CLOSE_WINDOW" forWindow:window values:values count:2 toRoot:YES];
}

- (BOOL)killClientOfWindow:(GWWindowID)window
{
  if (_display == NULL || window == 0) {
    return NO;
  }
  [self beginTrap];
  XKillClient(_display, window);
  [self endTrap];
  return YES;
}

- (BOOL)setIconGeometry:(NSRect)rect forWindow:(GWWindowID)window
{
  NSRect rounded = GWRoundRectOutward(rect);
  long values[4] = { (long)NSMinX(rounded), (long)NSMinY(rounded), (long)NSWidth(rounded),
                     (long)NSHeight(rounded) };

  return [self setLongs:values
                  count:4
                   type:@"CARDINAL"
               property:@"_NET_WM_ICON_GEOMETRY"
                 window:window];
}

- (BOOL)setSpatialPath:(NSString *)path forWindow:(GWWindowID)window
{
  if (_spatialPathProperty == nil) {
    return NO;
  }
  return [self setString:path property:_spatialPathProperty window:window];
}

- (NSString *)takeNavigationRequestOfWindow:(GWWindowID)window
{
  NSString *request;

  if (_navigationRequestProperty == nil) {
    return nil;
  }
  /* The window manager writes the request without sending this process
   * an event, so it is read and cleared here (S-PLAT-307). */
  request = [self stringOfProperty:_navigationRequestProperty window:window];
  if (request != nil) {
    [self deleteProperty:_navigationRequestProperty window:window];
  }
  return request;
}

#pragma mark Animations (S-PLAT-308 to S-PLAT-310)

- (BOOL)supportsWindowAnimations
{
  NSArray *supported = [self atomNamesOfProperty:@"_NET_SUPPORTED" window:[self rootWindow]];

  return [supported containsObject:@"_WINDOW_BIRTH_ANIMATION"] &&
         [supported containsObject:@"_WINDOW_CLOSE_ANIMATION"];
}

- (BOOL)requestBirthAnimationFrom:(NSRect)source
                               to:(NSRect)target
                             type:(long)type
                        forWindow:(GWWindowID)window
{
  long values[9];

  if (![self supportsWindowAnimations]) {
    return NO;
  }
  GWBirthAnimationValues(source, target, type, values);
  if (![self setLongs:values
                count:9
                 type:@"CARDINAL"
             property:@"_WINDOW_BIRTH_ANIMATION"
               window:window]) {
    return NO;
  }
  /* On the server before the toolkit's connection maps the window. */
  [self synchronize];
  return YES;
}

- (BOOL)requestCloseAnimationOfWindow:(GWWindowID)window to:(NSRect)target
{
  /* The message is about the window it is sent for; the window manager
   * reads the type first, then the rectangle (S-PLAT-310). */
  long values[5];
  BOOL sent;

  GWCloseAnimationValues(target, values);
  if (window == 0 || ![self supportsWindowAnimations]) {
    return NO;
  }
  sent = [self sendMessage:@"_WINDOW_CLOSE_ANIMATION"
                 forWindow:window
                    values:values
                     count:5
                    toRoot:YES];
  [self synchronize];
  return sent;
}

#pragma mark Pointer (S-PLAT-401, S-PLAT-402)

- (BOOL)getPointerLocation:(NSPoint *)location
{
  Window root, child;
  int rootX, rootY, x, y;
  unsigned int mask;

  if (_display == NULL) {
    return NO;
  }
  if (!XQueryPointer(_display, DefaultRootWindow(_display), &root, &child, &rootX, &rootY, &x, &y,
                     &mask)) {
    return NO;
  }
  if (location != NULL) {
    *location = NSMakePoint(rootX, rootY);
  }
  return YES;
}

#pragma mark Key grabs (S-PLAT-404 to S-PLAT-406)

/* The X modifier (a Mod bit) that the keycodes of the given keysyms set,
 * 0 when none of them is a modifier.  skip is a bit not to answer. */
- (unsigned int)modifierOfKeysyms:(const KeySym *)symbols
                            count:(int)count
                         skipping:(unsigned int)skip
{
  XModifierKeymap *map = XGetModifierMapping(_display);
  unsigned int mask = 0;

  for (int i = 0; map != NULL && i < count && mask == 0; i++) {
    KeyCode code = XKeysymToKeycode(_display, symbols[i]);
    for (int row = 3; code != 0 && row < 8 && mask == 0; row++) {
      for (int column = 0; column < map->max_keypermod; column++) {
        if (map->modifiermap[row * map->max_keypermod + column] == code && (1u << row) != skip) {
          mask = 1u << row;
          break;
        }
      }
    }
  }
  if (map != NULL) {
    XFreeModifiermap(map);
  }
  return mask;
}

/* The bit Num Lock sets in the modifier state: the modifier the keyboard
 * maps it to, Mod2 where it says nothing. */
- (unsigned int)numLockMask
{
  KeySym symbol = XK_Num_Lock;
  unsigned int mask = [self modifierOfKeysyms:&symbol count:1 skipping:0];
  return mask != 0 ? mask : Mod2Mask;
}

/* The bit of the Option key (S-PLAT-404): the modifier of the right Alt
 * key, which may be the one of the left Alt key as well (the common
 * keyboard; a press is then told apart by asking the keyboard).  Where the
 * right Alt key is no modifier, the one of Mode_switch or the third level
 * key stands in, as for S-PLAT-403. */
- (unsigned int)optionMask
{
  KeySym right = XK_Alt_R;
  KeySym stand[] = { XK_Mode_switch, XK_ISO_Level3_Shift };
  unsigned int mask = [self modifierOfKeysyms:&right count:1 skipping:0];
  if (mask == 0) {
    mask = [self modifierOfKeysyms:stand count:2 skipping:0];
  }
  return mask != 0 ? mask : Mod1Mask;
}

/* The X modifier bits of a shortcut, 0 in *mask's place when the keyboard
 * cannot say (a raw modifier that is the Num Lock bit).  NO when it
 * cannot be grabbed. */
- (BOOL)maskForModifiers:(GWKeyModifiers)modifiers into:(unsigned int *)result
{
  unsigned int mask = 0;
  unsigned int numLock = [self numLockMask];

  mask |= (modifiers & GWKeyModifierShift) ? ShiftMask : 0;
  mask |= (modifiers & GWKeyModifierControl) ? ControlMask : 0;
  mask |= (modifiers & GWKeyModifierCommand) ? Mod1Mask : 0;
  mask |= (modifiers & GWKeyModifierSuper) ? Mod4Mask : 0;
  mask |= (modifiers & GWKeyModifierOption) ? [self optionMask] : 0;
  mask |= (modifiers & GWKeyModifierMod2) ? Mod2Mask : 0;
  mask |= (modifiers & GWKeyModifierMod3) ? Mod3Mask : 0;
  mask |= (modifiers & GWKeyModifierMod5) ? Mod5Mask : 0;
  /* A shortcut cannot depend on a lock key, which every shortcut ignores. */
  if ((mask & numLock) != 0) {
    return NO;
  }
  *result = mask;
  return YES;
}

- (BOOL)keyGrabsAvailable
{
  return _display != NULL && _ownsDisplay;
}

- (BOOL)grabKey:(NSString *)keyName modifiers:(GWKeyModifiers)modifiers
{
  if (![self keyGrabsAvailable] || [keyName length] == 0) {
    return NO;
  }
  KeySym symbol = NoSymbol;
  for (NSString *name in GWShortcutKeysymNames(keyName)) {
    symbol = XStringToKeysym([name UTF8String]);
    if (symbol != NoSymbol) {
      break;
    }
  }
  KeyCode code = symbol != NoSymbol ? XKeysymToKeycode(_display, symbol) : 0;
  unsigned int mask = 0;
  if (code == 0 || ![self maskForModifiers:modifiers into:&mask]) {
    return NO;
  }
  unsigned int numLock = [self numLockMask];
  /* Caps Lock and Num Lock must not change which shortcut a key is, and
   * the server matches the modifier state exactly, so each combination of
   * the two lock bits is grabbed on its own (Q-B-0032). */
  unsigned int variants[4] = { 0, LockMask, numLock, LockMask | numLock };
  BOOL granted = YES;

  [self beginTrap];
  trapSawBadAccess = NO;
  for (int i = 0; i < 4; i++) {
    XGrabKey(_display, code, mask | variants[i], DefaultRootWindow(_display), False, GrabModeAsync,
             GrabModeAsync);
  }
  /* The sync collects the errors of the grabs. */
  XSync(_display, False);
  granted = !trapSawBadAccess;
  if (!granted) {
    /* A partial grab would take the key from the other client's shortcut
     * in some lock states only. */
    for (int i = 0; i < 4; i++) {
      XUngrabKey(_display, code, mask | variants[i], DefaultRootWindow(_display));
    }
  }
  [self endTrap];
  if (granted) {
    if (_grabs == nil) {
      _grabs = [[NSMutableArray alloc] init];
    }
    [_grabs addObject:@[ @(code), @(mask) ]];
    [self startWatchingSocket];
  }
  return granted;
}

- (void)releaseKeyGrabs
{
  if (_display == NULL) {
    return;
  }
  [self beginTrap];
  for (NSArray *grab in _grabs) {
    unsigned int numLock = [self numLockMask];
    unsigned int variants[4] = { 0, LockMask, numLock, LockMask | numLock };
    for (int i = 0; i < 4; i++) {
      XUngrabKey(_display, (KeyCode)[[grab objectAtIndex:0] unsignedIntValue],
                 [[grab objectAtIndex:1] unsignedIntValue] | variants[i],
                 DefaultRootWindow(_display));
    }
  }
  [self endTrap];
  [_grabs removeAllObjects];
}

- (void)setKeyHandler:(void (^)(NSString *, GWKeyModifiers))handler
{
  _keyHandler = [handler copy];
}

/* Turns a key press of a grab into the typed call.  The base symbol of
 * the key is used, so Shift does not change the name, and the lock bits
 * are dropped from the state. */
- (void)deliverKeyPress:(XKeyEvent *)event
{
  KeySym symbol = XLookupKeysym(event, 0);
  const char *name = symbol != NoSymbol ? XKeysymToString(symbol) : NULL;
  unsigned int state = event->state & ~(LockMask | [self numLockMask]);
  unsigned int option = [self optionMask];
  GWKeyModifiers modifiers = 0;

  if (_keyHandler == nil || name == NULL) {
    return;
  }
  modifiers |= (state & ShiftMask) ? GWKeyModifierShift : 0;
  modifiers |= (state & ControlMask) ? GWKeyModifierControl : 0;
  modifiers |= (state & Mod4Mask) ? GWKeyModifierSuper : 0;
  modifiers |= (state & Mod3Mask) && option != Mod3Mask ? GWKeyModifierMod3 : 0;
  modifiers |= (state & Mod5Mask) && option != Mod5Mask ? GWKeyModifierMod5 : 0;
  if (option == Mod1Mask) {
    /* One bit for both Alt keys: the keyboard says which is down. */
    if (state & Mod1Mask) {
      modifiers |= [self optionKeyIsDown] ? GWKeyModifierOption : GWKeyModifierCommand;
    }
  }
  else {
    modifiers |= (state & Mod1Mask) ? GWKeyModifierCommand : 0;
    modifiers |= (state & option) ? GWKeyModifierOption : 0;
  }
  _keyHandler([[NSString stringWithUTF8String:name] lowercaseString], modifiers);
}

#pragma mark Keyboard (S-PLAT-403)

- (BOOL)optionKeyIsDown
{
  KeySym keysym = XK_Alt_R;

  if (_display == NULL) {
    return NO;
  }
  if (XKeysymToKeycode(_display, keysym) == 0) {
    keysym = XK_Mode_switch;
  }
  return [self keysymIsDown:keysym];
}

- (NSString *)unshiftedCharacterOfKeyCode:(unsigned short)keyCode
{
  /* Level 0 of the first group: the key as it types alone.  Latin-1 keysyms
   * are their characters. */
  KeySym keysym =
      _display == NULL || keyCode == 0 ? NoSymbol : XkbKeycodeToKeysym(_display, keyCode, 0, 0);
  if (keysym < 0x20 || keysym > 0xff || (keysym > 0x7e && keysym < 0xa0)) {
    return nil;
  }
  unichar character = (unichar)keysym;
  return [NSString stringWithCharacters:&character length:1];
}

- (BOOL)keysymIsDown:(KeySym)keysym
{
  char keys[32];
  KeyCode code = _display == NULL || keysym == NoSymbol ? 0 : XKeysymToKeycode(_display, keysym);

  if (code == 0) {
    return NO;
  }
  XQueryKeymap(_display, keys);
  return (keys[code / 8] & (1 << (code % 8))) != 0;
}

/* The toolkit's Command keys: the ones its settings name, else the left Alt. */
- (BOOL)commandKeyIsDown
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSString *first = [defaults stringForKey:@"GSFirstCommandKey"];
  NSString *second = [defaults stringForKey:@"GSSecondCommandKey"];

  return [self keysymIsDown:first != nil ? XStringToKeysym([first UTF8String]) : XK_Alt_L] ||
         (second != nil && [self keysymIsDown:XStringToKeysym([second UTF8String])]);
}

- (BOOL)escapeKeyIsDown
{
  return [self keysymIsDown:XK_Escape];
}

- (BOOL)spaceKeyIsDown
{
  return [self keysymIsDown:XK_space];
}

/* The process that claims window or one of its descendants (a frame of a
 * reparenting window manager holds the client), 0 when none does. */
- (int)ownerOfWindow:(Window)window depth:(int)depth
{
  NSArray *pid = [self longsOfProperty:@"_NET_WM_PID" window:window];
  Window root, parent, *children = NULL;
  unsigned int count = 0, i;
  int owner = 0;

  if ([pid count] > 0) {
    return (int)[[pid objectAtIndex:0] longValue];
  }
  if (depth >= 3) {
    return 0;
  }
  [self beginTrap];
  if (!XQueryTree(_display, window, &root, &parent, &children, &count)) {
    count = 0;
  }
  [self endTrap];
  for (i = 0; i < count && owner == 0; i++) {
    owner = [self ownerOfWindow:children[i] depth:depth + 1];
  }
  if (children != NULL) {
    XFree(children);
  }
  return owner;
}

- (BOOL)window:(Window)window containsAny:(NSSet *)skipped depth:(int)depth
{
  Window root, parent, *children = NULL;
  unsigned int count = 0, i;
  BOOL found = [skipped containsObject:@(window)];

  if (found || depth >= 3) {
    return found;
  }
  [self beginTrap];
  if (!XQueryTree(_display, window, &root, &parent, &children, &count)) {
    count = 0;
  }
  [self endTrap];
  for (i = 0; i < count && !found; i++) {
    found = [self window:children[i] containsAny:skipped depth:depth + 1];
  }
  if (children != NULL) {
    XFree(children);
  }
  return found;
}

- (BOOL)pointerIsOverForeignWindowOfPid:(int)pid skipping:(NSArray *)ownWindows
{
  NSPoint pointer;
  Window root, parent, *children = NULL;
  unsigned int count = 0;
  NSSet *skipped = [NSSet setWithArray:ownWindows != nil ? ownWindows : @[]];
  int owner = 0;
  BOOL decided = NO;
  int i;

  if (_display == NULL || ![self getPointerLocation:&pointer]) {
    return NO;
  }
  [self beginTrap];
  if (!XQueryTree(_display, DefaultRootWindow(_display), &root, &parent, &children, &count)) {
    count = 0;
  }
  [self endTrap];
  /* Children come bottom first; the topmost viewable one under the
   * pointer that is not one of our pointer-transparent windows decides.
   * The toolkit ignores "ignores mouse" on X11, so they are skipped here. */
  for (i = (int)count - 1; i >= 0 && !decided; i--) {
    XWindowAttributes attributes;
    Status status;

    [self beginTrap];
    status = XGetWindowAttributes(_display, children[i], &attributes);
    [self endTrap];
    if (!status || attributes.map_state != IsViewable || attributes.class == InputOnly) {
      continue;
    }
    if (!NSPointInRect(
            pointer, NSMakeRect(attributes.x, attributes.y, attributes.width, attributes.height))) {
      continue;
    }
    if ([self window:children[i] containsAny:skipped depth:0]) {
      continue;
    }
    owner = [self ownerOfWindow:children[i] depth:0];
    decided = YES;
  }
  if (children != NULL) {
    XFree(children);
  }
  /* A window of unknown owner is not foreign: a wrong YES cancels an icon
   * move for no visible reason. */
  return decided && owner > 0 && owner != pid;
}

#pragma mark Client list (S-PLAT-501)

- (NSString *)titleOfWindow:(Window)window
{
  NSString *title = [self stringOfProperty:@"_NET_WM_NAME" window:window];

  return title != nil ? title : [self stringOfProperty:@"WM_NAME" window:window];
}

- (NSArray *)clientWindowsForTaskbar:(BOOL)taskbarOnly
{
  static NSSet *helperTypes;
  NSMutableArray *windows = [NSMutableArray array];
  NSArray *list = [self longsOfProperty:@"_NET_CLIENT_LIST" window:[self rootWindow]];

  if (helperTypes == nil) {
    helperTypes = [NSSet
        setWithObjects:@"_NET_WM_WINDOW_TYPE_UTILITY", @"_NET_WM_WINDOW_TYPE_SPLASH",
                       @"_NET_WM_WINDOW_TYPE_TOOLTIP", @"_NET_WM_WINDOW_TYPE_DOCK",
                       @"_NET_WM_WINDOW_TYPE_DESKTOP", @"_NET_WM_WINDOW_TYPE_MENU",
                       @"_NET_WM_WINDOW_TYPE_DROPDOWN_MENU", @"_NET_WM_WINDOW_TYPE_POPUP_MENU",
                       @"_NET_WM_WINDOW_TYPE_NOTIFICATION", @"_NET_WM_WINDOW_TYPE_TOOLBAR", nil];
  }
  for (NSNumber *value in list) {
    Window window = (Window)[value unsignedLongValue];
    NSArray *states = [self atomNamesOfProperty:@"_NET_WM_STATE" window:window];
    NSArray *types = [self atomNamesOfProperty:@"_NET_WM_WINDOW_TYPE" window:window];
    NSArray *pid = [self longsOfProperty:@"_NET_WM_PID" window:window];
    XClassHint hint = { NULL, NULL };
    XWindowAttributes attributes;
    NSString *instance = nil, *windowClass = nil;
    BOOL skips, mapped;
    Status status;

    [self beginTrap];
    status = XGetWindowAttributes(_display, window, &attributes);
    if (status && XGetClassHint(_display, window, &hint)) {
      instance = hint.res_name != NULL ? [NSString stringWithUTF8String:hint.res_name] : nil;
      windowClass = hint.res_class != NULL ? [NSString stringWithUTF8String:hint.res_class] : nil;
      if (hint.res_name != NULL) {
        XFree(hint.res_name);
      }
      if (hint.res_class != NULL) {
        XFree(hint.res_class);
      }
    }
    [self endTrap];
    if (!status) {
      continue; /* gone between the list and now */
    }
    skips = [states containsObject:@"_NET_WM_STATE_SKIP_TASKBAR"];
    for (NSString *type in types) {
      skips = skips || [helperTypes containsObject:type];
    }
    mapped = attributes.map_state == IsViewable;
    if (taskbarOnly ? skips : !mapped) {
      continue;
    }
    Window owner = None;
    [self beginTrap];
    XGetTransientForHint(_display, window, &owner);
    [self endTrap];
    GWClientWindow *client =
        [[GWClientWindow alloc] initWithID:window
                                     title:[self titleOfWindow:window]
                                     class:windowClass
                                  instance:instance
                                       pid:[pid count] > 0 ? [[pid objectAtIndex:0] intValue] : 0
                                    hidden:[states containsObject:@"_NET_WM_STATE_HIDDEN"]
                              skipsTaskbar:skips
                                    mapped:mapped];
    client.secondary = owner != None || [types containsObject:@"_NET_WM_WINDOW_TYPE_DIALOG"];
    [windows addObject:client];
  }
  return windows;
}

@end

#else /* no X11: S-PLAT-801, S-PLAT-802 */

@implementation GWWindowServer

+ (GWWindowServer *)sharedServer
{
  static GWWindowServer *shared;

  @synchronized(self) {
    if (shared == nil) {
      shared = [[GWWindowServer alloc] initWithDisplayName:nil];
    }
  }
  return shared;
}

- (instancetype)initWithDisplayName:(NSString *)displayName
{
  return [super init];
}

- (void)close
{
}

- (BOOL)connected
{
  return NO;
}

- (GWWindowID)windowIDForWindow:(NSWindow *)window
{
  return 0;
}

- (GWWindowID)rootWindow
{
  return 0;
}

- (NSSize)rootSize
{
  return NSZeroSize;
}

- (NSArray *)monitorRectsWithPrimaryIndex:(NSInteger *)primaryIndex
{
  if (primaryIndex != NULL) {
    *primaryIndex = -1;
  }
  return @[];
}

- (BOOL)sendMessage:(NSString *)type
          forWindow:(GWWindowID)window
             values:(const long *)values
              count:(NSUInteger)count
             toRoot:(BOOL)toRoot
{
  return NO;
}

- (NSArray *)longsOfProperty:(NSString *)name window:(GWWindowID)window
{
  return nil;
}

- (BOOL)setLongs:(const long *)values
           count:(NSUInteger)count
            type:(NSString *)type
        property:(NSString *)name
          window:(GWWindowID)window
{
  return NO;
}

- (NSString *)stringOfProperty:(NSString *)name window:(GWWindowID)window
{
  return nil;
}

- (BOOL)setString:(NSString *)value property:(NSString *)name window:(GWWindowID)window
{
  return NO;
}

- (void)deleteProperty:(NSString *)name window:(GWWindowID)window
{
}

- (void)synchronize
{
}

- (void)drainEvents
{
}

- (void)watchPropertiesOfWindow:(GWWindowID)window handler:(void (^)(GWWindowID, NSString *))handler
{
}

- (BOOL)hasCompositingManager
{
  return NO;
}

- (BOOL)setType:(GWWindowType)type forWindow:(GWWindowID)window
{
  return NO;
}

- (BOOL)setPid:(int)pid forWindow:(GWWindowID)window
{
  return NO;
}

- (BOOL)setInputRect:(NSRect)rect forWindow:(GWWindowID)window
{
  return NO;
}

- (BOOL)setVisibleRect:(NSRect)rect forWindow:(GWWindowID)window
{
  return NO;
}

- (BOOL)setShapeRects:(NSArray *)rects forWindow:(GWWindowID)window
{
  return NO;
}

- (BOOL)reserveRect:(NSRect)barRect atEdge:(GWScreenEdge)edge forWindow:(GWWindowID)window
{
  return NO;
}

- (BOOL)getWorkArea:(NSRect *)area
{
  return NO;
}

- (BOOL)getFrameExtents:(GWFrameExtents *)extents
               ofWindow:(GWWindowID)window
               attempts:(NSUInteger)attempts
{
  return NO;
}

- (BOOL)getContentRect:(NSRect *)rect ofWindow:(GWWindowID)window
{
  return NO;
}

- (BOOL)getRootRect:(NSRect *)rect ofWindow:(GWWindowID)window
{
  return NO;
}

- (BOOL)activateWindow:(GWWindowID)window
{
  return NO;
}

- (BOOL)inputFocusIsInWindow:(GWWindowID)window
{
  return NO;
}

- (BOOL)activateApplicationWithPid:(int)pid
{
  return NO;
}

- (BOOL)activateApplicationWithPid:(int)pid startedProcesses:(NSSet *)started
{
  return NO;
}

- (BOOL)setFullScreen:(BOOL)fullScreen forWindow:(GWWindowID)window
{
  return NO;
}

- (BOOL)isFullScreen:(GWWindowID)window
{
  return NO;
}

- (BOOL)minimizeWindow:(GWWindowID)window
{
  return NO;
}

- (BOOL)restoreWindow:(GWWindowID)window
{
  return NO;
}

- (BOOL)closeWindow:(GWWindowID)window
{
  return NO;
}

- (BOOL)killClientOfWindow:(GWWindowID)window
{
  return NO;
}

- (BOOL)setIconGeometry:(NSRect)rect forWindow:(GWWindowID)window
{
  return NO;
}

/* The path object only keeps the path (S-PLAT-801); nothing to publish. */
- (BOOL)setSpatialPath:(NSString *)path forWindow:(GWWindowID)window
{
  return NO;
}

- (NSString *)takeNavigationRequestOfWindow:(GWWindowID)window
{
  return nil;
}

- (BOOL)supportsWindowAnimations
{
  return NO;
}

- (BOOL)requestBirthAnimationFrom:(NSRect)source
                               to:(NSRect)target
                             type:(long)type
                        forWindow:(GWWindowID)window
{
  return NO;
}

- (BOOL)requestCloseAnimationOfWindow:(GWWindowID)window to:(NSRect)target
{
  return NO;
}

- (BOOL)getPointerLocation:(NSPoint *)location
{
  return NO;
}

- (BOOL)optionKeyIsDown
{
  return NO;
}

- (BOOL)commandKeyIsDown
{
  return NO;
}

- (BOOL)escapeKeyIsDown
{
  return NO;
}

- (NSString *)unshiftedCharacterOfKeyCode:(unsigned short)keyCode
{
  return nil;
}

- (BOOL)spaceKeyIsDown
{
  return NO;
}

- (BOOL)keyGrabsAvailable
{
  return NO;
}

- (BOOL)grabKey:(NSString *)keyName modifiers:(GWKeyModifiers)modifiers
{
  return NO;
}

- (void)releaseKeyGrabs
{
}

- (void)setKeyHandler:(void (^)(NSString *, GWKeyModifiers))handler
{
}

- (BOOL)pointerIsOverForeignWindowOfPid:(int)pid skipping:(NSArray *)ownWindows
{
  return NO;
}

- (NSArray *)clientWindowsForTaskbar:(BOOL)taskbarOnly
{
  return @[];
}

@end

#endif
