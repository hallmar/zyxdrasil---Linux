/*
 * ZyxdrasilPlugin.cpp
 *
 * the Zyxdrasil plugin for linux DAWs (VST3, CLAP, LV2; built with DPF): stereo audio in/out and
 * MIDI in. it carries the DAW's
 * audio to Zyxdrasil and back (build/linux/plugin_bridge, started by linux/zyxdrasil.sh) and passes
 * the DAW's MIDI on, to norns' virtual MIDI device. norns keeps running in its own window;
 * while the plugin plays, norns hears the DAW instead of the audio input and plays into the
 * DAW instead of the speakers. without Zyxdrasil running the plugin passes audio through.
 *
 * the network side: linux/bridge/bridge_client.h.
 */

#include "DistrhoPlugin.hpp"

#include "bridge_client.h"

START_NAMESPACE_DISTRHO

enum {
    kParamConnected = 0, // output: 1 while Zyxdrasil answers
    kParamCount
};

class ZyxdrasilPlugin : public Plugin {
  public:
    ZyxdrasilPlugin() : Plugin(kParamCount, 0, 0) {
        // what the bridge adds: one network block, and what is buffered before playing
        setLatency(NB_BLOCK + Bridge::kPrime);
    }

  protected:
    const char *getLabel() const override {
        return "Zyxdrasil";
    }

    const char *getDescription() const override {
        return "Zyxdrasil in a DAW track: the track's audio and MIDI go into Zyxdrasil, "
               "its sound comes back.";
    }

    const char *getMaker() const override {
        return "Zyxdrasil";
    }

    const char *getLicense() const override {
        return "GPL-3.0-or-later";
    }

    uint32_t getVersion() const override {
        return d_version(ZYXDRASIL_VERSION_MAJOR, ZYXDRASIL_VERSION_MINOR, ZYXDRASIL_VERSION_PATCH);
    }

    int64_t getUniqueId() const override {
        return d_cconst('s', 'k', 'n', 'p');
    }

    void initAudioPort(bool input, uint32_t index, AudioPort &port) override {
        port.groupId = kPortGroupStereo;
        Plugin::initAudioPort(input, index, port);
    }

    void initParameter(uint32_t index, Parameter &p) override {
        if (index != kParamConnected) {
            return;
        }
        p.hints = kParameterIsOutput | kParameterIsBoolean | kParameterIsInteger;
        p.name = "norns connected";
        p.shortName = "connected";
        p.symbol = "connected";
        p.ranges.min = 0.0f;
        p.ranges.max = 1.0f;
        p.ranges.def = 0.0f;
    }

    float getParameterValue(uint32_t index) const override {
        return index == kParamConnected && bridge_.connected() ? 1.0f : 0.0f;
    }

    void setParameterValue(uint32_t, float) override {
    }

    void activate() override {
        bridge_.start(getSampleRate());
    }

    void deactivate() override {
        bridge_.stop();
    }

    void run(const float **inputs, float **outputs, uint32_t frames, const MidiEvent *midiEvents,
             uint32_t midiEventCount) override {
        for (uint32_t i = 0; i < midiEventCount; i++) {
            const MidiEvent &ev = midiEvents[i];
            const uint8_t *data = ev.size > MidiEvent::kDataSize ? ev.dataExt : ev.data;
            if (data != nullptr) {
                bridge_.midi(data, ev.size);
            }
        }
        bridge_.process(inputs[0], inputs[1], outputs[0], outputs[1], frames);
    }

  private:
    Bridge bridge_;

    DISTRHO_DECLARE_NON_COPYABLE_WITH_LEAK_DETECTOR(ZyxdrasilPlugin)
};

Plugin *createPlugin() {
    return new ZyxdrasilPlugin();
}

END_NAMESPACE_DISTRHO
