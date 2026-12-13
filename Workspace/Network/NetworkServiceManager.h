/* NetworkServiceManager.h
 *  
 * Author: Simon Peter
 * Date: January 2026
 *
 */

#import <Foundation/Foundation.h>

@class NetworkServiceItem;

/**
 * Notification posted when the list of discovered services changes.
 * The userInfo dictionary contains:
 *   - "addedServices": NSArray of NetworkServiceItem objects that were added
 *   - "removedServices": NSArray of NetworkServiceItem objects that were removed
 */
extern NSString * const NetworkServicesDidChangeNotification;

/**
 * Notification posted when a service is fully resolved.
 * The userInfo dictionary contains:
 *   - "service": The NetworkServiceItem that was resolved
 */
extern NSString * const NetworkServiceDidResolveNotification;

/**
 * NetworkServiceManager is a singleton that manages mDNS service discovery
 * for network file sharing services (_sftp-ssh, _afpovertcp, and _webdav).
 *
 * This class can be used throughout Workspace to access the current list
 * of available network services.
 */
/* Whether an mDNS daemon accepts connections at one of the socket paths. */
BOOL GWMDNSDaemonListensAt(NSArray *paths);

@interface NetworkServiceManager : NSObject <NSNetServiceBrowserDelegate, NSNetServiceDelegate>
{
  NSNetServiceBrowser *sftpBrowser;
  NSNetServiceBrowser *afpBrowser;
  NSNetServiceBrowser *webdavBrowser;
  NSNetServiceBrowser *webdavsBrowser;  /* WebDAV over HTTPS */
  NSNetServiceBrowser *smbBrowser;
  NSMutableArray *services;           // Array of NetworkServiceItem
  NSMutableArray *pendingResolutions; // Array of NSNetService being resolved
  BOOL isSearching;
  BOOL mDNSAvailable;

  /* Background thread that runs the mDNS run loop so that daemon
     connection attempts never block the main thread / UI.
     Browsers are created on this thread and delegate callbacks
     arrive here; UI-facing notifications are posted to the main
     thread. */
  NSThread *networkThread;
  BOOL threadShouldStop;
}

/**
 * Returns the shared instance of the NetworkServiceManager.
 */
+ (instancetype)sharedManager;

/**
 * Returns YES if mDNS/DNS-SD support is available.
 */
- (BOOL)isMDNSAvailable;

/**
 * Starts browsing for network services if not already browsing.
 */
- (void)startBrowsing;

/**
 * Stops browsing for network services.
 */
- (void)stopBrowsing;

/**
 * Returns YES if currently browsing for services.
 */
- (BOOL)isBrowsing;

/**
 * Returns an array of all currently discovered NetworkServiceItem objects.
 * The returned array is a copy and can be safely used.
 */
- (NSArray *)allServices;

/**
 * Returns an array of SFTP/SSH service items only.
 */
- (NSArray *)sftpServices;

/**
 * Returns an array of AFP service items only.
 */
- (NSArray *)afpServices;

/**
 * Returns an array of WebDAV service items only.
 */
- (NSArray *)webdavServices;

/**
 * Returns an array of SMB service items only.
 */
- (NSArray *)smbServices;

/**
 * Adds an SMB host found by WS-Discovery or NetBIOS instead of mDNS, unless
 * the same host is already listed (by name or by address).
 * Safe to call from any thread.
 */
- (void)addManualSMBServiceWithName:(NSString *)name
                            address:(NSString *)ipAddress
                               port:(int)port
                           hostName:(NSString *)hostName;

/**
 * Removes a host that was added with
 * -addManualSMBServiceWithName:address:port:hostName:.
 */
- (void)removeManualSMBServiceNamed:(NSString *)name;

/**
 * Returns the number of discovered services.
 */
- (NSUInteger)serviceCount;

/**
 * Returns the service at the given index.
 */
- (NetworkServiceItem *)serviceAtIndex:(NSUInteger)index;

/**
 * Returns the service with the given identifier, or nil if not found.
 */
- (NetworkServiceItem *)serviceWithIdentifier:(NSString *)identifier;

@end
