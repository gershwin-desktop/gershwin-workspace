/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The search criteria as one data table (Search.md 1.3) and the query
 * model that the bar edits, the helper runs and a saved search stores
 * (S-SRCH-601, design note 1.8).  There is no per-criterion code for
 * building rows: the bar, the matcher, the predicate and the saved form
 * all read the table. */

#import <Foundation/Foundation.h>

/* The criteria (S-SRCH-100); the identifiers are stored user data. */
extern NSString *const GWSearchKind;
extern NSString *const GWSearchDateModified;
extern NSString *const GWSearchDateCreated;
extern NSString *const GWSearchName;
extern NSString *const GWSearchSize;
extern NSString *const GWSearchContents;
extern NSString *const GWSearchLabel;
extern NSString *const GWSearchTags;
extern NSString *const GWSearchOwner;
extern NSString *const GWSearchPermissions;
extern NSString *const GWSearchAnnotations;

/* Operators, stored by these names. */
extern NSString *const GWSearchContains;
extern NSString *const GWSearchNotContains;
extern NSString *const GWSearchStartsWith;
extern NSString *const GWSearchEndsWith;
extern NSString *const GWSearchIs;
extern NSString *const GWSearchIsNot;
extern NSString *const GWSearchGreaterThan;
extern NSString *const GWSearchLessThan;
extern NSString *const GWSearchToday;
extern NSString *const GWSearchWithin;
extern NSString *const GWSearchBefore;
extern NSString *const GWSearchAfter;
extern NSString *const GWSearchExactly;
extern NSString *const GWSearchIncludes;
extern NSString *const GWSearchContainsAny;
extern NSString *const GWSearchContainsAll;
extern NSString *const GWSearchWithExactly;
extern NSString *const GWSearchWithout;

typedef NS_ENUM(NSInteger, GWSearchValueType) {
  GWSearchValueText = 0,
  GWSearchValueSize,   /* bytes; the bar shows a number and a unit */
  GWSearchValueDate,   /* a date, or a span code for "within" */
  GWSearchValueChoice, /* a stable choice id from the criterion's list */
  GWSearchValueNone    /* the operator says it all ("is today") */
};

/* What the walker must read to decide (S-SRCH-211); cheapest first. */
typedef NS_ENUM(NSInteger, GWSearchCost) {
  GWSearchCostListing = 0, /* one lstat */
  GWSearchCostMetadata,    /* the metadata store of the item */
  GWSearchCostContents     /* the file's bytes */
};

typedef NS_OPTIONS(NSUInteger, GWSearchBackends) {
  GWSearchBackendWalker = 1 << 0,
  GWSearchBackendIndex = 1 << 1
};

/* The match control (S-SRCH-012).  The stored values and the order of the
 * segments differ; GWSearchMatchForSegment is the one table between them. */
typedef NS_ENUM(NSInteger, GWSearchMatch) { GWSearchMatchName = 0, GWSearchMatchContents = 1 };
NSArray *GWSearchMatchSegmentTitles(void);
GWSearchMatch GWSearchMatchForSegment(NSInteger segment);
NSInteger GWSearchSegmentForMatch(GWSearchMatch match);

@interface GWSearchCriterion : NSObject
@property (nonatomic, readonly, copy) NSString *identifier;
@property (nonatomic, readonly, copy) NSString *title;
/* The metadata attribute the predicate and the saved form use. */
@property (nonatomic, readonly, copy) NSString *attribute;
/* Operator names in menu order, with their titles. */
@property (nonatomic, readonly, copy) NSArray *operators;
@property (nonatomic, readonly, copy) NSArray *operatorTitles;
@property (nonatomic, readonly) GWSearchValueType valueType;
/* For choices: stable ids and their titles, in menu order. */
@property (nonatomic, readonly, copy) NSArray *choices;
@property (nonatomic, readonly, copy) NSArray *choiceTitles;
@property (nonatomic, readonly) GWSearchCost cost;
@property (nonatomic, readonly) GWSearchBackends backends;

/* In the order rows offer them (S-SRCH-101): what the field cannot say
 * first.  Choices the system lacks are left out (S-SRCH-115). */
+ (NSArray *)allCriteria;
+ (instancetype)criterionWithIdentifier:(NSString *)identifier;
/* The value type of operator: "is today" needs none, "within" a span. */
- (GWSearchValueType)valueTypeForOperator:(NSString *)op;
@end

/* The spans "within" offers (S-SRCH-111), as stored codes: "1d" ... "6m". */
NSArray *GWSearchSpanCodes(void);
NSArray *GWSearchSpanTitles(void);

/* Kind of a path by the groups of S-SRCH-110 (image, movie, music,
 * document by extension, compared without case). */
NSString *GWSearchKindOfExtension(NSString *extension);

/* The content type each Kind choice stands for in a metadata query and a
 * saved search (S-SRCH-601, S-SRCH-504); kinds without one are missing. */
NSDictionary *GWSearchKindContentTypes(void);

/* One row of the bar: a criterion, its operator and its value. */
@interface GWSearchRow : NSObject <NSCopying>
+ (instancetype)rowWithCriterion:(NSString *)identifier operator:(NSString *)op value:(id)value;
@property (nonatomic, copy) NSString *criterion;
@property (nonatomic, copy) NSString *op;
@property (nonatomic, copy) id value;
/* Nothing to look for yet: left out of the query (S-SRCH-014). */
- (BOOL)isEmpty;
- (NSDictionary *)propertyList;
+ (instancetype)rowWithPropertyList:(NSDictionary *)plist;
@end

/* Where a search looks. */
extern NSString *const GWSearchScopeComputer;

/* The query model (design note 1.8): scope, field text, match, rows. */
@interface GWSearchSpec : NSObject <NSCopying>
/* A folder path, or GWSearchScopeComputer. */
@property (nonatomic, copy) NSString *scope;
@property (nonatomic, copy) NSString *text;
@property (nonatomic) GWSearchMatch match;
@property (nonatomic, copy) NSArray *rows;
/* Folders a walk of the computer never enters (S-SRCH-212); data. */
@property (nonatomic, readonly, copy) NSArray *excludedPaths;
/* Dot files are neither results nor walked into, as the windows do not
 * show them (S-SRCH-221): the setting when the search runs, sent along. */
@property (nonatomic) BOOL hidesDotFiles;

/* The roots to walk: the folder, or "/" for the computer. */
- (NSArray *)roots;
/* The rows that take part: the non-empty rows, plus the field's text as a
 * name or contents row unless a row of that criterion exists (S-SRCH-102). */
- (NSArray *)effectiveRows;
/* Something to look for (S-SRCH-200). */
- (BOOL)hasSomethingToFind;
/* Only the walker can answer a row of owner or annotations; the index
 * answers attribute rows only (S-SRCH-210). */
- (GWSearchBackends)backends;

/* The metadata predicate with the documented comparison forms (S-SRCH-601);
 * relative dates resolved against now. */
- (NSPredicate *)predicateAtDate:(NSDate *)now;

- (NSDictionary *)propertyList;
+ (instancetype)specWithPropertyList:(NSDictionary *)plist;
@end

/* The calendar range a date row means when run at now (S-SRCH-230):
 * start inclusive, end exclusive; either may be nil for open ends. */
BOOL GWSearchDateRange(GWSearchRow *row, NSDate *now, NSDate **start, NSDate **end);
