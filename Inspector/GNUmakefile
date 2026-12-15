
PACKAGE_NAME = gworkspace
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

FRAMEWORK_NAME = Inspector
include Version

Inspector_PRINCIPAL_CLASS = Inspector
Inspector_HAS_RESOURCE_BUNDLE = yes

Inspector_RESOURCE_FILES = \
    Resources/English.lproj \
    Resources/German.lproj \
    Resources/French.lproj \
    Resources/Japanese.lproj

Inspector_LANGUAGES = Resources/English Resources/German Resources/French Resources/Japanese

# The Objective-C source files to be compiled

Inspector_OBJC_FILES = \
         Inspector.m \
         FinderInfoModel.m \
         InfoModel.m \
         InfoControls.m \
         InfoIconWell.m \
         InfoWindow.m \
         FinderInfoLocker.m \
         SummaryInfoModel.m \
         SummaryInfoWindow.m

Inspector_HEADER_FILES = \
         Inspector.h

LIBRARIES_DEPEND_UPON += -lFSNode -lGSMetadata -lDSStore
LIBRARIES_DEPEND_UPON += $(GUI_LIBS) $(FND_LIBS) $(OBJC_LIBS) $(SYSTEM_LIBS)

ifeq ($(findstring darwin, $(GNUSTEP_TARGET_OS)), darwin)
  ifeq ($(OBJC_RUNTIME_LIB), gnu)
    SHARED_LD_POSTFLAGS += -lgnustep-base -lgnustep-gui -lFSNode
  endif
endif

include GNUmakefile.preamble

-include GNUmakefile.local

include $(GNUSTEP_MAKEFILES)/framework.make

include GNUmakefile.postamble
