// The DAW plugin's description for DPF (third-party/DPF): src/plugin/zyxdrasil_plugin.cpp.
//
// The CLAP and LV2 ids are those of the plugin the earlier app (main) shipped, so a DAW
// project that has Zyxdrasil on a track finds it again. The VST3 ids are new: "Zyxd" is
// Zyxdrasil's brand (VST3 projects saved with main's plugin don't find this one).

#pragma once

#define DISTRHO_PLUGIN_BRAND "Zyxdrasil"
#define DISTRHO_PLUGIN_NAME "Zyxdrasil"
#define DISTRHO_PLUGIN_URI "urn:zyxdrasil:norns-plugin"
#define DISTRHO_PLUGIN_CLAP_ID "zyxdrasil.norns-plugin"
#define DISTRHO_PLUGIN_BRAND_ID Zyxd   // VST3: four letters each
#define DISTRHO_PLUGIN_UNIQUE_ID zdaw

#define DISTRHO_PLUGIN_HAS_UI 0
#define DISTRHO_PLUGIN_IS_RT_SAFE 1
#define DISTRHO_PLUGIN_NUM_INPUTS 2
#define DISTRHO_PLUGIN_NUM_OUTPUTS 2
#define DISTRHO_PLUGIN_WANT_MIDI_INPUT 1
#define DISTRHO_PLUGIN_WANT_LATENCY 1

// an effect that takes MIDI: the track's sound goes in, Zyxdrasil's comes out
#define DISTRHO_PLUGIN_VST3_CATEGORIES "Fx|Stereo"
#define DISTRHO_PLUGIN_CLAP_FEATURES "audio-effect", "stereo"
#define DISTRHO_PLUGIN_LV2_CATEGORY "lv2:UtilityPlugin"
