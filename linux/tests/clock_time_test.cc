/*
 * clock_time_test.cc: norns' clocks keep time when PipeWire changes the jack driver.
 *
 * matron's clocks (clock.sleep, clock.sync, the beat count) read clock_get_system_time. on a
 * norns that is jack's frame count; under PipeWire the frame count jumps when the driver
 * changes (a bluetooth speaker switching profile, a DAW taking the sound card), and a jump back
 * froze every clock until the count passed its old value again. here the jack time is a stand-in
 * that jumps back, then forward: the clock time and the beat count must follow the wall clock.
 *
 *   c++ -std=gnu++17 -DNORNS_LINUX_PC -I matron/src linux/tests/clock_time_test.cc -lpthread \
 *      -o /tmp/ctt && /tmp/ctt
 */

#include <math.h>
#include <stdio.h>
#include <time.h>

#include "clock.cc"

// the jack time the test sets: what jack_client_get_current_time would return
static double fake_jack_time = 5000.0;
double jack_client_get_current_time() {
    return fake_jack_time;
}

// the rest of matron that clock.cc calls: not used here
double clock_internal_get_beat() { return 0; }
double clock_internal_get_tempo() { return 0; }
void clock_internal_start(double, bool) {}
void clock_internal_stop() {}
double clock_midi_get_beat() { return 0; }
double clock_midi_get_tempo() { return 0; }
double clock_link_get_beat() { return 0; }
double clock_link_get_tempo() { return 0; }
void clock_link_join_session() {}
void clock_link_leave_session() {}
uint64_t clock_link_number_of_peers() { return 0; }
double clock_crow_get_beat() { return 0; }
double clock_crow_get_tempo() { return 0; }
void clock_scheduler_reset_sync_events() {}
void clock_scheduler_reschedule_sync_events() {}
union event_data *event_data_new(event_t) { return NULL; }
void event_post(union event_data *) {}

static int failures = 0;

static void check(bool ok, const char *what, double got) {
    printf("  %s %s (%.3f)\n", ok ? "ok  " : "FAIL", what, got);
    if (!ok) {
        failures++;
    }
}

static void wait_ms(int ms) {
    struct timespec ts = {0, ms * 1000000L};
    nanosleep(&ts, NULL);
}

int main() {
    clock_reference_t ref;
    clock_reference_init(&ref); // beat 0, half a second a beat (120 bpm)

    double t0 = clock_get_system_time();
    fake_jack_time = 10.0; // the new driver counts from far lower: jack time jumps back
    wait_ms(100);
    double t1 = clock_get_system_time();
    check(t1 - t0 > 0.05 && t1 - t0 < 0.5, "time goes on after jack jumps back", t1 - t0);

    double b1 = clock_get_reference_beat(&ref);
    check(b1 > 0.1 && b1 < 1.0, "beats go on after jack jumps back", b1);

    fake_jack_time = 90000.0; // another driver, counting from far higher: jack jumps forward
    wait_ms(100);
    double t2 = clock_get_system_time();
    check(t2 - t1 > 0.05 && t2 - t1 < 0.5, "time does not leap when jack jumps forward", t2 - t1);

    double b2 = clock_get_reference_beat(&ref);
    check(b2 - b1 > 0.1 && b2 - b1 < 1.0, "beats do not leap when jack jumps forward", b2 - b1);

    if (failures) {
        printf("%d failed\n", failures);
        return 1;
    }
    printf("clocks keep time across jack driver changes\n");
    return 0;
}
