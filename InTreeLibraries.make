# SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
#
# Link against the libraries built in this tree, not their installed copies.
#
# gnustep-make passes its own library directory (-L/System/Library/Libraries,
# its LDFLAGS) to the linker ahead of every directory a makefile names in
# ADDITIONAL_LIB_DIRS or in its *_LIBS.  A library that is built here and also
# installed (FSNode, GSMetadata, DSStore, DBKit, MDKit, ...) is then linked
# from the older installed copy, and a link that needs a function added since
# fails.  Only ADDITIONAL_LDFLAGS come before gnustep-make's directory, so
# every -L a makefile names that lies inside this tree, wherever it names it,
# is repeated there.  Others (/usr/pkg/lib and the like) keep their place
# behind the system's.
#
# Include it from every makefile that links an in-tree library:
#   include ../InTreeLibraries.make
#
# It is evaluated when the linker runs, so it sees directories added after
# the include and the libraries of whichever target is being linked.

IN_TREE_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))

IN_TREE_LINK_VARIABLES = ADDITIONAL_LIB_DIRS ADDITIONAL_TOOL_LIBS \
  ADDITIONAL_GUI_LIBS ADDITIONAL_OBJC_LIBS ADDITIONAL_LIBRARY_LIBS \
  $(addprefix $(GNUSTEP_INSTANCE)_,LIB_DIRS TOOL_LIBS GUI_LIBS OBJC_LIBS \
  BUNDLE_LIBS LIBRARY_LIBS LIBRARIES_DEPEND_UPON)

# Each -L as an absolute path, then only those under the tree's root.
IN_TREE_LIB_DIRS = $(filter $(IN_TREE_ROOT)/%,$(abspath $(patsubst -L%,%,\
  $(filter -L%,$(foreach v,$(IN_TREE_LINK_VARIABLES),$($(v)))))))

ADDITIONAL_LDFLAGS += $(addprefix -L,$(IN_TREE_LIB_DIRS))
