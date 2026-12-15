// norns' "virtual" MIDI device (SYSTEM > DEVICES > MIDI) as the ALSA sequencer shows it:
// client "Zyxdrasil", port "Zyxdrasil MIDI" (patches/norns/05-midi-port-name.patch). What
// Zyxdrasil sends to "virtual" comes out of that port; what goes into it, Zyxdrasil hears
// from "virtual". The plugin host listens to it, the DAW bridge plays into it.

#pragma once

#include <alsa/asoundlib.h>
#include <stdbool.h>

// norns' port, if norns runs
bool norns_midi_find(snd_seq_t *seq, int *client, int *port);

// links our port `mine` with norns' port: hearing it (from_norns) or playing into it, unless
// they are linked already. Again whenever norns comes back (its port is then a new one).
// true when it links them now, with norns' port in *client, *port
bool norns_midi_link(snd_seq_t *seq, int mine, bool from_norns, int *client, int *port);
