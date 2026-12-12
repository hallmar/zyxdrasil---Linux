/*
 * DistrhoPluginInfo.h: the Zyxdrasil plugin (VST3 / CLAP / LV2, linux/plugin/ZyxdrasilPlugin.cpp)
 */

#pragma once

#define DISTRHO_PLUGIN_BRAND "Zyxdrasil"
#define DISTRHO_PLUGIN_NAME "Zyxdrasil"
#define DISTRHO_PLUGIN_URI "urn:zyxdrasil:norns-plugin"
#define DISTRHO_PLUGIN_CLAP_ID "zyxdrasil.norns-plugin"

// VST3 ids: four characters each
#define DISTRHO_PLUGIN_BRAND_ID Skld
#define DISTRHO_PLUGIN_UNIQUE_ID sknp

#define DISTRHO_PLUGIN_HAS_UI 0
#define DISTRHO_PLUGIN_IS_RT_SAFE 1
#define DISTRHO_PLUGIN_NUM_INPUTS 2
#define DISTRHO_PLUGIN_NUM_OUTPUTS 2
#define DISTRHO_PLUGIN_WANT_MIDI_INPUT 1
#define DISTRHO_PLUGIN_WANT_LATENCY 1

// an effect with MIDI in (the AUv3 is a "music effect")
#define DISTRHO_PLUGIN_VST3_CATEGORIES "Fx|Stereo"
#define DISTRHO_PLUGIN_CLAP_FEATURES "audio-effect", "stereo"
#define DISTRHO_PLUGIN_LV2_CATEGORY "lv2:UtilityPlugin"
