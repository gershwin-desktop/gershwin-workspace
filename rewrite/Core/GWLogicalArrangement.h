/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Arrange Logically (Views.md section 1.6, S-VIEW-050 to S-VIEW-066): the
 * places of the icons of a folder laid out by what each item is for.  Pure
 * computation on names, so it runs and is tested without a display; the
 * view only measures the names and applies the result. */

#import <Foundation/Foundation.h>

/* The roles of S-VIEW-053 and S-VIEW-054. */
typedef NS_ENUM(NSInteger, GWLogicalRole) {
  GWLogicalRoleEntryPoint = 0,
  GWLogicalRoleMainArtifact,
  GWLogicalRoleEntryNote,
  GWLogicalRoleSource,
  GWLogicalRoleDocumentation,
  GWLogicalRoleExample,
  GWLogicalRoleContainer,
  GWLogicalRoleBuild,
  GWLogicalRoleAsset,
  GWLogicalRoleTest,
  GWLogicalRoleUtility,
  GWLogicalRoleUnknown,
  GWLogicalRoleProjectMetadata,
  GWLogicalRoleInfrastructure
};

/* The role of one item by its on-disk name, before the folder's own name
 * and the choice of one entry point are taken into account. */
GWLogicalRole GWLogicalRoleOfName(NSString *name, BOOL folder);

/* Ordering weight of a role (S-VIEW-055). */
double GWLogicalImportance(GWLogicalRole role);

/* Width of a name on one line in the view's font, or a negative value when
 * no font can measure it (S-VIEW-060). */
typedef CGFloat (^GWLogicalNameWidth)(NSString *name);

@interface GWLogicalArrangement : NSObject

/* names: the shown items in the view's item order; folders: those of them
 * that are folders or links to folders; width: the visible width of the
 * icon view.  nameWidth may be nil. */
- (instancetype)initWithNames:(NSArray *)names
                      folders:(NSSet *)folders
                inFolderNamed:(NSString *)folderName
                     iconSize:(CGFloat)iconSize
                        width:(CGFloat)width
                    nameWidth:(GWLogicalNameWidth)nameWidth;

/* Icon center by name, origin top left, y down (S-VIEW-062). */
@property (nonatomic, readonly) NSDictionary *places;
/* The one item kept as the entry point (S-VIEW-056), or nil. */
@property (nonatomic, readonly) NSString *entryPoint;
/* The items named gnumakefile in any case (S-VIEW-065). */
@property (nonatomic, readonly) NSArray *buildMains;

/* A folder holding a .git directory (S-VIEW-066). */
+ (BOOL)isSourceCheckout:(NSString *)folder;

@end
