/*
 * gpiod.h stand-in for a linux computer without norns hardware (NORNS_LINUX_PC): included by
 * hardware/screen/ssd1322.h, which declares nothing that needs it. the oled is replaced by
 * platform/linux/hardware_null.cc, and libgpiod need not be installed.
 */
#pragma once
