## Zyxdrasil for Linux

For Ubuntu 24.04 and Linux Mint 22, on a 64-bit Intel or AMD PC (x86_64).

**Install or update:** open a terminal (on Mint: Ctrl+Alt+T), paste this line and press
Enter. It downloads the newest release and installs it with apt, which also installs what
Zyxdrasil needs: SuperCollider, PipeWire's JACK library and the other libraries.

```
cd /tmp && curl -fLO https://github.com/hallmar/zyxdrasil---Linux/releases/latest/download/zyxdrasil_amd64.deb && sudo apt install ./zyxdrasil_amd64.deb
```

Then start **Zyxdrasil** from the menu, or run `zyxdrasil` in a terminal. Your projects,
samples and settings are kept in `~/zyxdrasil`.

**Zyxdrasil** (https://github.com/hallmar/zyxdrasil) comes in the package, with its
programs built from their source: a new version of Zyxdrasil comes as a new package. The
app never uses the internet.

**The window** has the screen, the keys and encoders, and under them INPUT (MIC, SYS,
PLUG or OFF: your microphone or interface, the sound of every other program, a CLAP
instrument, or nothing; SYSTEM > AUDIO picks MIC's device, such as a synth with USB audio,
and which two of its inputs), the plugin's window, OUT and MUTE, and COLOR (white, orange, green or blue).
Above the keys, DSP and DROP say how the sound keeps up: the audio load, and the dropouts
(clicks) since the start; click them to set DROP to 0.
**Grids, arcs, crow and MIDI devices over USB** work as on a norns. For them, add yourself
to two groups once, then log out and back in: `sudo usermod -aG dialout,input $USER`

**In a DAW:** the package installs the Zyxdrasil plugin (VST3, CLAP, LV2). On a track
while Zyxdrasil runs, the track's sound and MIDI go into Zyxdrasil and its sound comes
back into the track. `Zyxdrasil-linux-x86_64-plugins.tar.gz` is the plugin on its own, for
a Zyxdrasil built from source; don't install both.

**Check the downloads:** `sha256sum -c --ignore-missing SHA256SUMS-linux.txt`

Built on norns v3.0.2 by monome; not affiliated with monome.
