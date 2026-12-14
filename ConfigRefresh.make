# SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# ConfigRefresh.make - included from the GNUmakefile.postamble of each
# directory that runs its own configure.
#
# The files configure writes from templates (GNUmakefile.in, config.h.in)
# are not in git, so a pull that changes a template leaves the old file in
# place, and a build then asks for sources that are gone. The generated
# GNUmakefile depends on every template config.status writes from, so GNU
# make writes them all again and starts over before entering any
# subproject. A newer configure is rerun with the options it was given.

ifneq ($(wildcard config.status),)
CONFIG_REFRESH_OUTPUTS := $(shell sed -n \
  -e 's/^config_files="\(.*\)"$$/\1/p' \
  -e 's/^config_headers="\(.*\)"$$/\1/p' config.status)

GNUmakefile: config.status $(addsuffix .in,$(CONFIG_REFRESH_OUTPUTS))
	./config.status

config.status: configure
	./config.status --recheck
endif
