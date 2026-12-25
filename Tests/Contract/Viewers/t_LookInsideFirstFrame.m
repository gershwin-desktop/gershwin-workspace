/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_LookInsideFirstFrame.m - Look Inside shows the preview of a picture, a
 * PDF and a text at once (S-LOOK-013): the first frame of the window that
 * is drawn, read back from the X server, already shows the picture, the
 * page or the lines of text, not the item's icon and facts first.  The
 * window is the large one of S-LOOK-009.
 *
 * A frame counts as drawn once the control strip along its bottom shows
 * its buttons.  The picture and the PDF page are red, so their preview is a
 * red middle; a text's preview has its first lines in the top left corner,
 * where icon and facts, centered, leave the window empty.
 *
 * As measured on the old application: it shows the picture and the text in
 * the first frame, but a PDF first as icon and facts, with the page some
 * time later (WTP_PASS_FIXED).  Without poppler's pdftoppm no application
 * renders PDF pages, so the PDF part is left out there. */

#import "ViewersCommon.h"
#import <AppKit/AppKit.h>
#import <X11/Xlib.h>
#import <X11/Xutil.h>

static Display *X;

static NSData *RedPicture(int w, int h)
{
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                   pixelsWide: w
                                                                   pixelsHigh: h
                                                                bitsPerSample: 8
                                                              samplesPerPixel: 3
                                                                     hasAlpha: NO
                                                                     isPlanar: NO
                                                               colorSpaceName: NSDeviceRGBColorSpace
                                                                  bytesPerRow: w * 3
                                                                 bitsPerPixel: 24]
                            autorelease];
  unsigned char *p = [rep bitmapData];
  int i;

  for (i = 0; i < w * h; i++)
    {
      p[i * 3] = 230;
      p[i * 3 + 1] = 20;
      p[i * 3 + 2] = 20;
    }
  return [rep representationUsingType: NSPNGFileType properties: [NSDictionary dictionary]];
}

/* A one-page PDF, the page all red but for a white margin, with its
 * cross-reference table. */
static NSData *RedPDF(void)
{
  NSString *content = @"0.9 0.08 0.08 rg 20 20 572 752 re f\n";
  NSArray *objects = [NSArray arrayWithObjects:
    @"<</Type/Catalog/Pages 2 0 R>>",
    @"<</Type/Pages/Count 1/Kids[3 0 R]>>",
    @"<</Type/Page/Parent 2 0 R/MediaBox[0 0 612 792]/Contents 4 0 R/Resources<<>>>>",
    [NSString stringWithFormat: @"<</Length %lu>>\nstream\n%@endstream",
              (unsigned long)[content length], content],
    nil];
  NSMutableString *pdf = [NSMutableString stringWithString: @"%PDF-1.4\n"];
  NSMutableArray *offsets = [NSMutableArray array];
  NSUInteger i, xref;

  for (i = 0; i < [objects count]; i++)
    {
      [offsets addObject: [NSNumber numberWithUnsignedLong: [pdf length]]];
      [pdf appendFormat: @"%lu 0 obj\n%@\nendobj\n", (unsigned long)i + 1,
           [objects objectAtIndex: i]];
    }
  xref = [pdf length];
  [pdf appendFormat: @"xref\n0 %lu\n0000000000 65535 f \n", (unsigned long)[objects count] + 1];
  for (i = 0; i < [offsets count]; i++)
    {
      [pdf appendFormat: @"%010lu 00000 n \n", [[offsets objectAtIndex: i] unsignedLongValue]];
    }
  [pdf appendFormat: @"trailer\n<</Size %lu/Root 1 0 R>>\nstartxref\n%lu\n%%%%EOF\n",
       (unsigned long)[objects count] + 1, (unsigned long)xref];
  return [pdf dataUsingEncoding: NSASCIIStringEncoding];
}

/* Windows come and go while the tree is walked. */
static int Ignore(Display *d, XErrorEvent *e)
{
  return 0;
}

/* The viewable client window named title below w, or None: the window
 * manager's frame around it bears the name too, but no class. */
static Window Named(Window w, const char *title)
{
  Window rootw, parent, *kids = NULL, found = None;
  unsigned int n = 0, i;
  char *name = NULL;
  XWindowAttributes a;
  XClassHint hint;

  Atom type;
  int format;
  unsigned long count = 0, after;

  /* The toolkit writes the names as UTF-8, which XFetchName does not read. */
  if (XGetWindowProperty(X, w, XInternAtom(X, "_NET_WM_NAME", False), 0, 1024, False,
                         AnyPropertyType, &type, &format, &count, &after,
                         (unsigned char **)&name) == Success && name != NULL)
    {
      BOOL same = format == 8 && strcmp(name, title) == 0;
      BOOL client = NO;

      XFree(name);
      if (same && XGetClassHint(X, w, &hint))
        {
          client = hint.res_class != NULL && hint.res_class[0] != 0;
          XFree(hint.res_name);
          XFree(hint.res_class);
        }
      if (client && XGetWindowAttributes(X, w, &a) && a.map_state == IsViewable)
        {
          return w;
        }
    }
  if (XQueryTree(X, w, &rootw, &parent, &kids, &n))
    {
      for (i = 0; i < n && found == None; i++)
        {
          found = Named(kids[i], title);
        }
      if (kids != NULL)
        {
          XFree(kids);
        }
    }
  return found;
}

static void RGB(XImage *im, int x, int y, int *r, int *g, int *b)
{
  unsigned long p = XGetPixel(im, x, y);

  *r = (int)((p & im->red_mask) >> 16);
  *g = (int)((p & im->green_mask) >> 8);
  *b = (int)(p & im->blue_mask);
}

/* Pixels in the box (top left origin) that are dark: text, a frame. */
static int Dark(XImage *im, int x0, int y0, int x1, int y1)
{
  int x, y, n = 0, r, g, b;

  for (y = MAX(0, y0); y < MIN(im->height, y1); y++)
    {
      for (x = MAX(0, x0); x < MIN(im->width, x1); x++)
        {
          RGB(im, x, y, &r, &g, &b);
          n += (r + g + b) < 300;
        }
    }
  return n;
}

/* The share of the box that is the red of the fixtures. */
static double Red(XImage *im, int x0, int y0, int x1, int y1)
{
  int x, y, n = 0, all = 0, r, g, b;

  for (y = MAX(0, y0); y < MIN(im->height, y1); y++)
    {
      for (x = MAX(0, x0); x < MIN(im->width, x1); x++)
        {
          RGB(im, x, y, &r, &g, &b);
          n += r > 180 && g < 80 && b < 80;
          all++;
        }
    }
  return all > 0 ? (double)n / all : 0;
}

/* The strip along the bottom holds at least the Open button: the frame has
 * been drawn. */
static BOOL Drawn(XImage *im)
{
  return Dark(im, im->width / 2, im->height - 60, im->width, im->height) > 40;
}

/* Presses Space on name in w and answers the first drawn frame of its
 * window, or NULL.  The caller frees it. */
static XImage *FirstFrame(WTPClient *c, NSNumber *w, NSString *name)
{
  NSDate *limit;
  XImage *im = NULL;

  [c.app selectItems: [NSArray arrayWithObject: name] inWindow: w];
  [c waitUntilIdle: 20.0];
  [c.app typeKeys: @" " inWindow: w];
  limit = [NSDate dateWithTimeIntervalSinceNow: 8.0];
  while ([limit timeIntervalSinceNow] > 0)
    {
      Window win = Named(DefaultRootWindow(X), [name UTF8String]);

      if (win != None)
        {
          XWindowAttributes a;

          XGetWindowAttributes(X, win, &a);
          im = XGetImage(X, win, 0, 0, a.width, a.height, AllPlanes, ZPixmap);
          if (im != NULL && Drawn(im))
            {
              return im;
            }
          if (im != NULL)
            {
              XDestroyImage(im);
              im = NULL;
            }
        }
      [NSThread sleepForTimeInterval: 0.005];
    }
  return NULL;
}

/* Whether a program is on the path: the PDF pages come from poppler's
 * pdftoppm where it is installed (S-LOOK-103). */
static BOOL HasTool(NSString *tool)
{
  NSString *path = [[[NSProcessInfo processInfo] environment] objectForKey: @"PATH"];
  NSEnumerator *e = [[path componentsSeparatedByString: @":"] objectEnumerator];
  NSString *dir;

  while ((dir = [e nextObject]) != nil)
    {
      if ([[NSFileManager defaultManager]
            isExecutableFileAtPath: [dir stringByAppendingPathComponent: tool]])
        {
          return YES;
        }
    }
  return NO;
}

static NSNumber *Shown(WTPClient *c, NSString *title)
{
  NSArray *all = [c.app windows];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *d = [all objectAtIndex: i];

      if ([[d objectForKey: WTPWindowVisible] boolValue]
          && [[d objectForKey: WTPWindowTitle] isEqual: title])
        {
          return [d objectForKey: WTPWindowNumber];
        }
    }
  return nil;
}

static void Unlook(WTPClient *c, NSString *name)
{
  NSNumber *panel = Shown(c, name);

  if (panel != nil)
    {
      [c.app typeKeys: @" " inWindow: panel];
      [c waitUntilIdle: 20.0];
    }
  VPOLL(3.0, Shown(c, name) == nil);
  [NSThread sleepForTimeInterval: 0.3];
}

/* The red share of the middle of the preview area, above the strip. */
static double RedMiddle(XImage *im)
{
  int mx = im->width / 2, my = (im->height - 60) / 2;

  return Red(im, mx - 30, my - 30, mx + 30, my + 30);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("S-LOOK-013 Look Inside shows the preview in its first frame")
    NSString *root, *d;
    NSNumber *w;
    NSMutableString *lines = [NSMutableString string];
    XImage *im;
    int i, rootWidth;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    X = XOpenDisplay(getenv("WTP_DISPLAY"));
    if (X == NULL)
      {
        SKIP("the X server of the application cannot be reached")
      }
    XSetErrorHandler(Ignore);
    rootWidth = DisplayWidth(X, DefaultScreen(X));
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"lookfirst");
    d = VMkdir(root, @"d");
    [RedPicture(320, 240) writeToFile: [d stringByAppendingPathComponent: @"red.png"]
                           atomically: NO];
    [RedPDF() writeToFile: [d stringByAppendingPathComponent: @"red.pdf"] atomically: NO];
    for (i = 0; i < 100; i++)
      {
        [lines appendString: @"MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM\n"];
      }
    [lines writeToFile: [d stringByAppendingPathComponent: @"notes.txt"] atomically: NO
              encoding: NSUTF8StringEncoding error: NULL];
    w = VOpen(client, d, YES);
    VFocus(client, w);

    im = FirstFrame(client, w, @"red.png");
    PASS(im != NULL, "Space opens Look Inside on a picture and it is drawn")
    if (im != NULL)
      {
        PASS(RedMiddle(im) > 0.9, "the first frame shows the picture (red share %.2f)",
             RedMiddle(im))
        PASS(fabs(im->width - floor(rootWidth * 0.8)) <= 1.5,
             "in a window 80 percent of the screen wide (%d of %d)", im->width, rootWidth)
        XDestroyImage(im);
      }
    Unlook(client, @"red.png");

    im = FirstFrame(client, w, @"notes.txt");
    PASS(im != NULL, "Space opens Look Inside on a text and it is drawn")
    if (im != NULL)
      {
        int dark = Dark(im, 0, 0, im->width / 3, 90);

        PASS(dark > 150, "the first frame shows the lines of the text from the top left (%d)",
             dark)
        XDestroyImage(im);
      }
    Unlook(client, @"notes.txt");

    if (HasTool(@"pdftoppm"))
      {
        im = FirstFrame(client, w, @"red.pdf");
        PASS(im != NULL, "Space opens Look Inside on a PDF and it is drawn")
        if (im != NULL)
          {
            WTP_PASS_FIXED(RedMiddle(im) > 0.9, "S-LOOK-013",
                           "the first frame shows the page, not icon and facts first "
                           "(red share %.2f)", RedMiddle(im));
            XDestroyImage(im);
          }
        Unlook(client, @"red.pdf");
      }
    else
      {
        NSLog(@"pdftoppm is not installed: no PDF pages to show, the PDF part is left out");
      }

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("S-LOOK-013 Look Inside shows the preview in its first frame")

  [pool release];
  return 0;
}
