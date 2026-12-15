// Zyxdrasil in a DAW track (VST3, CLAP and LV2, made with DPF): the track's sound and MIDI
// go to Zyxdrasil, running in its own window next to the DAW, and Zyxdrasil's sound comes
// back into the track. Zyxdrasil's side is the DAW bridge (src/bridge/daw_bridge.c); the
// talking between them, src/plugin/daw_link_client.hpp. Without Zyxdrasil the plugin
// passes the track's sound through.

#include "DistrhoPlugin.hpp"

#include "daw_link_client.hpp"

START_NAMESPACE_DISTRHO

class ZyxdrasilPlugin : public Plugin {
  public:
    enum { kAnswers, kParameters };

    ZyxdrasilPlugin() : Plugin(kParameters, 0, 0) {
        link_.set_buffer(getBufferSize());
        setLatency(link_.latency());
    }

  protected:
    const char *getLabel() const override { return "Zyxdrasil"; }
    const char *getDescription() const override {
        return "Zyxdrasil in a track: the track's sound and MIDI go to Zyxdrasil, its sound comes back.";
    }
    const char *getMaker() const override { return "Zyxdrasil"; }
    const char *getLicense() const override { return "GPL-3.0-or-later"; }
    uint32_t getVersion() const override {
        return d_version(ZYXDRASIL_MAJOR, ZYXDRASIL_MINOR, ZYXDRASIL_PATCH);
    }
    int64_t getUniqueId() const override { return d_cconst('s', 'k', 'n', 'p'); }

    void initAudioPort(bool input, uint32_t index, AudioPort &port) override {
        port.groupId = kPortGroupStereo;
        Plugin::initAudioPort(input, index, port);
    }

    // one value for the DAW to show: whether Zyxdrasil answers
    void initParameter(uint32_t index, Parameter &p) override {
        if (index != kAnswers) {
            return;
        }
        p.hints = kParameterIsOutput | kParameterIsBoolean | kParameterIsInteger;
        p.name = "Zyxdrasil answers";
        p.shortName = "answers";
        p.symbol = "answers";
        p.ranges.min = 0.0f;
        p.ranges.max = 1.0f;
        p.ranges.def = 0.0f;
    }
    float getParameterValue(uint32_t index) const override {
        return index == kAnswers && link_.zyxdrasil_answers() ? 1.0f : 0.0f;
    }
    void setParameterValue(uint32_t, float) override {}

    void activate() override {
        link_.start(getSampleRate(), getBufferSize());
        setLatency(link_.latency());
    }
    void deactivate() override { link_.stop(); }

    void bufferSizeChanged(uint32_t frames) override {
        link_.set_buffer(frames);
        setLatency(link_.latency());
    }

    void run(const float **inputs, float **outputs, uint32_t frames, const MidiEvent *events,
             uint32_t count) override {
        for (uint32_t i = 0; i < count; i++) {
            const MidiEvent &e = events[i];
            const uint8_t *bytes = e.size > MidiEvent::kDataSize ? e.dataExt : e.data;
            if (bytes != nullptr) {
                link_.midi(bytes, e.size);
            }
        }
        link_.process(inputs[0], inputs[1], outputs[0], outputs[1], frames);
    }

  private:
    zyxdrasil::DawLinkClient link_;

    DISTRHO_DECLARE_NON_COPYABLE_WITH_LEAK_DETECTOR(ZyxdrasilPlugin)
};

Plugin *createPlugin() { return new ZyxdrasilPlugin(); }

END_NAMESPACE_DISTRHO
