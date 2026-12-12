## Zyxdrasil for Linux

For Linux Mint 22 and Ubuntu 24.04, on a 64-bit Intel or AMD PC (x86_64).

**Install or update:** open a terminal (on Mint: Ctrl+Alt+T), paste this line and press
Enter. It downloads the newest release and installs it with apt, which also installs what
Zyxdrasil needs: SuperCollider, PipeWire's JACK library and the other libraries.

```
cd /tmp && curl -fLO https://github.com/hallmar/zyxdrasil---Linux/releases/latest/download/zyxdrasil_amd64.deb && sudo apt install ./zyxdrasil_amd64.deb
```

Then start **Zyxdrasil** from the menu, or run `zyxdrasil` in a terminal. Your projects and
samples are kept in `~/zyxdrasil`.

**The Zyxdrasil script** is fetched from its own repository
(https://github.com/hallmar/zyxdrasil) on the first start, so you always get its newest
version. Update it later from maiden (http://127.0.0.1:5000/maiden). This package is the
framework it runs on; a new script version never needs a new package. The package brings
audiowaveform, which Zyxdrasil draws its waveforms with, and aubio for its auto slices.

**The window** has the screen, the keys and encoders, a virtual grid, arc, MIDI keyboard and
crow, and MIC / SYS / OFF: record the microphone or interface, or the sound of every other
app. **Grids, arcs, crow and MIDI devices over USB** work too. For grids, arcs, crow and USB
keyboards, add yourself to two groups once, then log out and back in:
`sudo usermod -aG dialout,input $USER`

**Plugins on their own:** `Zyxdrasil-linux-x86_64-plugins.tar.gz` has the VST3, CLAP and LV2
plugins, for a computer where Zyxdrasil is built from source. The .deb already installs them
system-wide, so don't install both. The plugin sends the track into Zyxdrasil and brings its
sound back into the track, so Zyxdrasil has to be running.

**Check the downloads:** `sha256sum -c --ignore-missing SHA256SUMS-linux.txt`

Built on norns by monome; not affiliated with monome.
