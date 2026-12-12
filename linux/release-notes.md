## Linux (Skuld)

For Linux Mint 22 and Ubuntu 24.04, on a 64-bit Intel or AMD PC (x86_64).

**Install or update Skuld:** open a terminal (on Mint: Ctrl+Alt+T), paste this line and
press Enter. It downloads the newest release and installs it with apt, which also installs
what Skuld needs: SuperCollider, PipeWire's JACK library and the other libraries.

```
cd /tmp && curl -fLO https://github.com/hallmar/Skuld/releases/latest/download/skuld_amd64.deb && sudo apt install ./skuld_amd64.deb
```

Then start **Skuld** from the menu, or run `skuld` in a terminal. maiden, the web editor,
opens at http://127.0.0.1:5000/maiden. Your scripts and data go in `~/norns/dust`.

**zyxdrasil**, the tracker, is installed from GitHub on the first start (as maiden's
`;install` would), so you always get its newest version, and maiden can update it. The
package brings audiowaveform, which zyxdrasil draws its waveforms with, and aubio for its
auto slices.

**The window** is the norns device. It has a virtual grid, arc, MIDI keyboard
and crow, and MIC / SYS / OFF: record the microphone or interface, or the sound of every
other app, straight into a script. **Grids, arcs, crow and MIDI devices over USB** work
too. For grids, arcs, crow and USB keyboards, add yourself to two groups once, then log out
and back in: `sudo usermod -aG dialout,input $USER`

**Plugins on their own:** `Skuld-linux-x86_64-plugins.tar.gz` has the VST3, CLAP
and LV2 plugins, for a computer where Skuld is built from source. The .deb already installs
them system-wide, so don't install both. The plugin sends the track into norns and brings
norns' sound back into the track, so Skuld has to be running.

**Check the downloads:** `sha256sum -c --ignore-missing SHA256SUMS-linux.txt`

An unofficial community port, not affiliated with monome.
