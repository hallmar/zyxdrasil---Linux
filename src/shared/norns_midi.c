// norns' "virtual" MIDI device: see norns_midi.h.

#include "norns_midi.h"

#include <string.h>

#define NORNS_CLIENT "Zyxdrasil"
#define NORNS_PORT "Zyxdrasil MIDI"

bool norns_midi_find(snd_seq_t *seq, int *client, int *port) {
    snd_seq_client_info_t *who;
    snd_seq_port_info_t *where;
    snd_seq_client_info_alloca(&who);
    snd_seq_port_info_alloca(&where);
    snd_seq_client_info_set_client(who, -1);
    while (snd_seq_query_next_client(seq, who) >= 0) {
        if (strcmp(snd_seq_client_info_get_name(who), NORNS_CLIENT) != 0) {
            continue;
        }
        snd_seq_port_info_set_client(where, snd_seq_client_info_get_client(who));
        snd_seq_port_info_set_port(where, -1);
        while (snd_seq_query_next_port(seq, where) >= 0) {
            if (strcmp(snd_seq_port_info_get_name(where), NORNS_PORT) == 0) {
                *client = snd_seq_port_info_get_client(where);
                *port = snd_seq_port_info_get_port(where);
                return true;
            }
        }
    }
    return false;
}

bool norns_midi_link(snd_seq_t *seq, int mine, bool from_norns, int *client, int *port) {
    if (!norns_midi_find(seq, client, port)) {
        return false;
    }
    snd_seq_addr_t norns = {.client = (unsigned char)*client, .port = (unsigned char)*port};
    snd_seq_addr_t ours = {.client = (unsigned char)snd_seq_client_id(seq), .port = (unsigned char)mine};
    snd_seq_port_subscribe_t *link;
    snd_seq_port_subscribe_alloca(&link);
    snd_seq_port_subscribe_set_sender(link, from_norns ? &norns : &ours);
    snd_seq_port_subscribe_set_dest(link, from_norns ? &ours : &norns);
    if (snd_seq_get_port_subscription(seq, link) == 0) {
        return false; // linked already
    }
    return snd_seq_subscribe_port(seq, link) == 0;
}
