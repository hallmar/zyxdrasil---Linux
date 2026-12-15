#!/usr/bin/make -f
# The DAW plugin, made with DPF (third-party/DPF): make -C src/plugin (linux/build.sh runs it)
#   build/daw-plugin/Zyxdrasil.vst3/   Zyxdrasil.clap   Zyxdrasil.lv2/ (main's build uses build/plugin)

NAME = Zyxdrasil
FILES_DSP = zyxdrasil_plugin.cpp

REPO := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/../..)
DPF_PATH = $(REPO)/third-party/DPF
DPF_TARGET_DIR = $(REPO)/build/daw-plugin
DPF_BUILD_DIR = $(REPO)/build/daw-plugin/obj

include $(DPF_PATH)/Makefile.plugins.mk

# the link's protocol (src/bridge/daw_link.h)
BUILD_CXX_FLAGS += -I$(REPO)/src/bridge -std=gnu++17
# the version: linux/VERSION, major.minor.patch
VERSION_PARTS := $(subst ., ,$(strip $(file < $(REPO)/linux/VERSION)))
BUILD_CXX_FLAGS += -DZYXDRASIL_MAJOR=$(word 1,$(VERSION_PARTS)) -DZYXDRASIL_MINOR=$(word 2,$(VERSION_PARTS)) \
	-DZYXDRASIL_PATCH=$(word 3,$(VERSION_PARTS))
# no path of this computer (it holds the user's name) in the binaries
BUILD_C_FLAGS += -ffile-prefix-map=$(REPO)=.
BUILD_CXX_FLAGS += -ffile-prefix-map=$(REPO)=.
LINK_FLAGS += -pthread

TARGETS = vst3 clap lv2_dsp

all: $(TARGETS) lv2_description

# an LV2 plugin is described by .ttl files beside it: DPF's generator writes them from the
# built plugin (the generator is built here, under build/, not in the submodule)
DESCRIBER = $(DPF_TARGET_DIR)/lv2_ttl_generator
$(DESCRIBER): $(DPF_PATH)/utils/lv2-ttl-generator/lv2_ttl_generator.c
	$(CC) $< -o $@ -ldl

lv2_description: lv2_dsp $(DESCRIBER)
	cd $(DPF_TARGET_DIR)/$(NAME).lv2 && $(DESCRIBER) ./$(NAME)_dsp.so

.PHONY: lv2_description
