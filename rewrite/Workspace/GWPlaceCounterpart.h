/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Option on a Go item or a sidebar place goes to the same place of the
 * other domain (S-VIEW-363, Q-B-0038, Q-B-0245).  Plain functions with no
 * object state, so one rule serves the menu and the sidebar. */

#import <Foundation/Foundation.h>

/* The Applications folders of the user and of the system domain, as the
 * domain search paths name them; nil when a domain has none. */
NSString *GWUserApplicationsPath(void);
NSString *GWSystemApplicationsPath(void);

/* The counterpart of path given the folders that pair up: home with the
 * root folder, and the user's with the system's Applications folder.  nil
 * when the place has none.  Compares standardized paths and touches no
 * file. */
NSString *GWPlaceCounterpart(NSString *path, NSString *home, NSString *userApplications,
                             NSString *systemApplications);

/* The place to open for path: its counterpart when option is set and that
 * folder exists, else path itself (S-VIEW-363). */
NSString *GWPlaceAfterOption(NSString *path, BOOL option, NSString *home,
                             NSString *userApplications, NSString *systemApplications);

/* The same with this user's home and the real domains. */
NSString *GWPlaceCounterpartOfPath(NSString *path);
NSString *GWPlaceForOption(NSString *path, BOOL option);
