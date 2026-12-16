# __GENERATED__ makefile marker
#

include $(GNUSTEP_MAKEFILES)/common.make
-include ../GNUmakefile.super

GNUSTEP_OBJ_DIR=./obj

TEST_TOOL_NAME =  t_ADPreserve t_AliasFile t_DSStoreBackgroundPicture t_DSStoreColumns t_DSStoreComment t_DSStoreCrafted t_DSStoreCyclicBTree t_DSStoreDeepTree t_DSStoreFullNode t_DSStoreInterop t_DSStoreParity t_DSStoreRecordTypes t_DSStoreReplaceEntry t_DSStoreReview t_DSStoreVTypes t_DSStoreViewWindowInterop t_DSStoreWriter t_FSNAlias t_FSNAliasCreate t_FSNAliasInterop t_FSNAliasOwnership t_FSNAliasReview t_GSAppleDouble t_GSAppleDoubleReview t_GSFileMetadata t_GSFileMetadataReview t_GSMetaDataInterop t_SidecarExport t_TransportPolicy t_VolumeLayout

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework

ifeq ($(gcov),yes)
ADDITIONAL_OBJCFLAGS += -ftest-coverage -fprofile-arcs
ADDITIONAL_OBJCCFLAGS += -ftest-coverage -fprofile-arcs
ADDITIONAL_LDFLAGS += -ftest-coverage -fprofile-arcs
ADDITIONAL_TOOL_LIBS+=-lgcov
endif

ADDITIONAL_OBJCFLAGS += -Wno-deprecated
ADDITIONAL_OBJCCFLAGS += -Wno-deprecated


t_ADPreserve_OBJC_FILES=t_ADPreserve.m
t_AliasFile_OBJC_FILES=t_AliasFile.m
t_DSStoreBackgroundPicture_OBJC_FILES=t_DSStoreBackgroundPicture.m
t_DSStoreColumns_OBJC_FILES=t_DSStoreColumns.m
t_DSStoreComment_OBJC_FILES=t_DSStoreComment.m
t_DSStoreCrafted_OBJC_FILES=t_DSStoreCrafted.m
t_DSStoreCyclicBTree_OBJC_FILES=t_DSStoreCyclicBTree.m
t_DSStoreDeepTree_OBJC_FILES=t_DSStoreDeepTree.m
t_DSStoreFullNode_OBJC_FILES=t_DSStoreFullNode.m
t_DSStoreInterop_OBJC_FILES=t_DSStoreInterop.m
t_DSStoreParity_OBJC_FILES=t_DSStoreParity.m
t_DSStoreRecordTypes_OBJC_FILES=t_DSStoreRecordTypes.m
t_DSStoreReplaceEntry_OBJC_FILES=t_DSStoreReplaceEntry.m
t_DSStoreReview_OBJC_FILES=t_DSStoreReview.m
t_DSStoreVTypes_OBJC_FILES=t_DSStoreVTypes.m
t_DSStoreViewWindowInterop_OBJC_FILES=t_DSStoreViewWindowInterop.m
t_DSStoreWriter_OBJC_FILES=t_DSStoreWriter.m
t_FSNAlias_OBJC_FILES=t_FSNAlias.m
t_FSNAliasCreate_OBJC_FILES=t_FSNAliasCreate.m
t_FSNAliasInterop_OBJC_FILES=t_FSNAliasInterop.m
t_FSNAliasOwnership_OBJC_FILES=t_FSNAliasOwnership.m
t_FSNAliasReview_OBJC_FILES=t_FSNAliasReview.m
t_GSAppleDouble_OBJC_FILES=t_GSAppleDouble.m
t_GSAppleDoubleReview_OBJC_FILES=t_GSAppleDoubleReview.m
t_GSFileMetadata_OBJC_FILES=t_GSFileMetadata.m
t_GSFileMetadataReview_OBJC_FILES=t_GSFileMetadataReview.m
t_GSMetaDataInterop_OBJC_FILES=t_GSMetaDataInterop.m
t_SidecarExport_OBJC_FILES=t_SidecarExport.m
t_TransportPolicy_OBJC_FILES=t_TransportPolicy.m
t_VolumeLayout_OBJC_FILES=t_VolumeLayout.m

-include GNUmakefile.preamble
-include make-check.mak
include $(GNUSTEP_MAKEFILES)/test-tool.make
-include GNUmakefile.postamble

after-clean::
	rm -f core core.* *.core \
	test_*.out test_*.err \
	tests.log tests.sum oldtests.log oldtests.sum

