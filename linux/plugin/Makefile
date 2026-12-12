#!/usr/bin/make -f
# the Zyxdrasil plugin (VST3, CLAP, LV2) with DPF (third-party/DPF): make -C linux/plugin
# binaries in build/plugin: Zyxdrasil.vst3/, Zyxdrasil.clap, Zyxdrasil.lv2/. see readme-linux.md

NAME = Zyxdrasil

FILES_DSP = ZyxdrasilPlugin.cpp

ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/../..)
DPF_TARGET_DIR = $(ROOT)/build/plugin
DPF_BUILD_DIR = $(ROOT)/build/plugin/obj

include $(ROOT)/third-party/DPF/Makefile.plugins.mk

# the AUv3's network side (bridge_client.h, bridge_protocol.h)
BUILD_CXX_FLAGS += -I$(ROOT)/linux/bridge -std=gnu++17
# the version, from linux/VERSION (also the package's, linux/make-release.sh)
ZYXDRASIL_VERSION := $(subst ., ,$(strip $(file < $(ROOT)/linux/VERSION)))
BUILD_CXX_FLAGS += -DZYXDRASIL_VERSION_MAJOR=$(word 1,$(ZYXDRASIL_VERSION)) \
	-DZYXDRASIL_VERSION_MINOR=$(word 2,$(ZYXDRASIL_VERSION)) -DZYXDRASIL_VERSION_PATCH=$(word 3,$(ZYXDRASIL_VERSION))
# build paths (they contain the user name) stay out of the binaries
BUILD_C_FLAGS += -ffile-prefix-map=$(ROOT)=/build/norns
BUILD_CXX_FLAGS += -ffile-prefix-map=$(ROOT)=/build/norns
LINK_FLAGS += -pthread

TARGETS += vst3
TARGETS += clap
TARGETS += lv2_dsp

all: $(TARGETS) lv2_ttl

# the LV2 bundle's manifest.ttl and Zyxdrasil_dsp.ttl, from the built plugin (DPF's generator,
# built in build/plugin, not in the submodule)
TTL_GEN = $(DPF_TARGET_DIR)/lv2_ttl_generator
$(TTL_GEN): $(DPF_PATH)/utils/lv2-ttl-generator/lv2_ttl_generator.c
	$(CC) $< -o $@ -ldl

lv2_ttl: lv2_dsp $(TTL_GEN)
	cd $(DPF_TARGET_DIR)/Zyxdrasil.lv2 && $(TTL_GEN) ./Zyxdrasil_dsp.so

.PHONY: lv2_ttl
