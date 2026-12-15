// The DAW plugin's side of the link to Zyxdrasil (src/bridge/daw_link.h): the DAW's render
// thread hands over the track's sound and MIDI and takes Zyxdrasil's sound; a thread of the
// plugin's own does the talking, over UDP to the bridge on 127.0.0.1.
//
// The render thread never waits: it only fills and empties queues (one writer, one reader
// each) and nudges the link's thread through an eventfd. Without Zyxdrasil (no answer for
// half a second) the plugin passes the track's sound through.
//
// Zyxdrasil's answer to a block comes after the render call that sent it, so the sound
// back starts once a DAW buffer and two datagrams of it are queued: that is the plugin's
// latency, as the DAW is told.

#pragma once

#include <arpa/inet.h>
#include <atomic>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <netinet/in.h>
#include <poll.h>
#include <sys/eventfd.h>
#include <sys/socket.h>
#include <thread>
#include <time.h>
#include <unistd.h>
#include <vector>

#include "daw_link.h"

namespace zyxdrasil {

// steady seconds, as the link's thread and the render thread both read them
inline double steady_seconds() {
    timespec steady;
    clock_gettime(CLOCK_MONOTONIC, &steady);
    return (double)steady.tv_sec + steady.tv_nsec * 1e-9;
}

// stereo frames, left and right after each other; one side puts, the other takes
class FrameQueue {
  public:
    explicit FrameQueue(size_t frames) : room_(frames), samples_(frames * 2) {}

    size_t held() const { return put_.load(std::memory_order_acquire) - taken_.load(std::memory_order_acquire); }
    size_t free_room() const { return room_ - held(); }

    // from planar channels
    void put(const float *left, const float *right, size_t n) {
        size_t at = put_.load(std::memory_order_relaxed);
        for (size_t i = 0; i < n; i++) {
            size_t k = ((at + i) % room_) * 2;
            samples_[k] = left[i];
            samples_[k + 1] = right[i];
        }
        put_.store(at + n, std::memory_order_release);
    }
    // from frames as they are in a datagram
    void put_frames(const float *frames, size_t n) {
        size_t at = put_.load(std::memory_order_relaxed);
        for (size_t i = 0; i < n * 2; i++) {
            samples_[((at * 2) + i) % (room_ * 2)] = frames[i];
        }
        put_.store(at + n, std::memory_order_release);
    }
    // into planar channels (NULL: dropped)
    void take(float *left, float *right, size_t n) {
        size_t at = taken_.load(std::memory_order_relaxed);
        for (size_t i = 0; left != nullptr && i < n; i++) {
            size_t k = ((at + i) % room_) * 2;
            left[i] = samples_[k];
            right[i] = samples_[k + 1];
        }
        taken_.store(at + n, std::memory_order_release);
    }
    void take_frames(float *frames, size_t n) {
        size_t at = taken_.load(std::memory_order_relaxed);
        for (size_t i = 0; i < n * 2; i++) {
            frames[i] = samples_[((at * 2) + i) % (room_ * 2)];
        }
        taken_.store(at + n, std::memory_order_release);
    }

  private:
    size_t room_;
    std::vector<float> samples_;
    std::atomic<size_t> put_{0}, taken_{0};
};

// whole MIDI messages, each with its length before it; one side puts, the other takes
class MessageQueue {
  public:
    // false (and nothing put) without room, or for a message longer than 255 bytes
    bool put(const uint8_t *bytes, size_t n) {
        size_t at = put_.load(std::memory_order_relaxed);
        if (n == 0 || n > 255 || sizeof bytes_ - (at - taken_.load(std::memory_order_acquire)) < n + 1) {
            return false;
        }
        bytes_[at % sizeof bytes_] = (uint8_t)n;
        for (size_t i = 0; i < n; i++) {
            bytes_[(at + 1 + i) % sizeof bytes_] = bytes[i];
        }
        put_.store(at + 1 + n, std::memory_order_release);
        return true;
    }
    // as many whole messages as fit in `room` bytes, one after the other; their length
    size_t take(uint8_t *out, size_t room) {
        size_t at = taken_.load(std::memory_order_relaxed);
        size_t end = put_.load(std::memory_order_acquire);
        size_t n = 0;
        while (at < end) {
            size_t length = bytes_[at % sizeof bytes_];
            if (n + length > room) {
                break;
            }
            for (size_t i = 0; i < length; i++) {
                out[n + i] = bytes_[(at + 1 + i) % sizeof bytes_];
            }
            n += length;
            at += 1 + length;
        }
        taken_.store(at, std::memory_order_release);
        return n;
    }

  private:
    uint8_t bytes_[16384];
    std::atomic<size_t> put_{0}, taken_{0};
};

class DawLinkClient {
  public:
    static constexpr size_t kQueueFrames = 32768;
    static constexpr double kSilentAfter = 0.5; // no answer this long: Zyxdrasil isn't there

    DawLinkClient() : outward_(kQueueFrames), homeward_(kQueueFrames) {}
    ~DawLinkClient() { stop(); }

    // the DAW starts playing the plugin: its rate and its largest buffer
    void start(double rate, uint32_t most_frames) {
        stop();
        daw_rate_ = (uint32_t)rate;
        set_buffer(most_frames);
        outward_.take(nullptr, nullptr, outward_.held());
        homeward_.take(nullptr, nullptr, homeward_.held());
        sounding_ = false;
        socket_ = socket(AF_INET, SOCK_DGRAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
        nudge_ = eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK);
        if (socket_ < 0 || nudge_ < 0) {
            close_fds();
            return;
        }
        const char *asked = getenv("ZYXDRASIL_DAW_PORT");
        sockaddr_in bridge = {};
        bridge.sin_family = AF_INET;
        bridge.sin_port = htons((uint16_t)(asked != nullptr ? atoi(asked) : DAWLINK_PORT));
        bridge.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        // connected: only the bridge's answers come in
        if (connect(socket_, (sockaddr *)&bridge, sizeof bridge) != 0) {
            close_fds();
            return;
        }
        talking_.store(true);
        thread_ = std::thread([this] { talk(); });
    }

    // the DAW stops playing it
    void stop() {
        if (!talking_.exchange(false)) {
            close_fds();
            return;
        }
        nudge();
        thread_.join();
        dawlink_head_t bye = head(DAWLINK_STOP, 0, 0);
        send(socket_, &bye, sizeof bye, 0);
        close_fds();
    }

    // the latency the plugin adds, in frames: what has to be queued before the sound starts
    uint32_t latency() const { return (uint32_t)start_at_; }
    void set_buffer(uint32_t most_frames) { start_at_ = most_frames + 2 * DAWLINK_FRAMES; }

    bool zyxdrasil_answers() const { return steady_seconds() - heard_at_.load() < kSilentAfter; }

    //// the render thread

    void midi(const uint8_t *bytes, size_t n) { notes_.put(bytes, n); }

    void process(const float *in_left, const float *in_right, float *out_left, float *out_right, size_t n) {
        if (outward_.free_room() >= n) {
            outward_.put(in_left, in_right, n);
        }
        nudge();
        if (!zyxdrasil_answers()) {
            // no Zyxdrasil: the track as it is, and nothing old kept for when it comes
            if (out_left != in_left) {
                memmove(out_left, in_left, n * sizeof(float));
            }
            if (out_right != in_right) {
                memmove(out_right, in_right, n * sizeof(float));
            }
            homeward_.take(nullptr, nullptr, homeward_.held());
            sounding_ = false;
            return;
        }
        if (!sounding_ && homeward_.held() >= start_at_) {
            // keep only the latest: the sound comes back exactly the latency late
            homeward_.take(nullptr, nullptr, homeward_.held() - start_at_);
            sounding_ = true;
        }
        if (sounding_ && homeward_.held() >= n) {
            homeward_.take(out_left, out_right, n);
            return;
        }
        // not yet, or it ran short: silence, and queue up again
        memset(out_left, 0, n * sizeof(float));
        memset(out_right, 0, n * sizeof(float));
        sounding_ = false;
    }

  private:
    dawlink_head_t head(uint8_t what, uint16_t count, uint32_t block) const {
        dawlink_head_t h;
        h.tag = DAWLINK_TAG;
        h.version = DAWLINK_VERSION;
        h.what = what;
        h.count = count;
        h.block = block;
        h.rate = daw_rate_;
        return h;
    }

    void nudge() {
        if (nudge_ >= 0) {
            uint64_t one = 1;
            ssize_t ignored = write(nudge_, &one, sizeof one);
            (void)ignored;
        }
    }

    void close_fds() {
        if (socket_ >= 0) {
            close(socket_);
        }
        if (nudge_ >= 0) {
            close(nudge_);
        }
        socket_ = nudge_ = -1;
    }

    // the link's thread: sends what the render thread queued, takes Zyxdrasil's answers
    void talk() {
        uint8_t datagram[DAWLINK_MOST_BYTES];
        float frames[DAWLINK_FRAMES * 2];
        uint32_t block = 0;
        while (talking_.load()) {
            pollfd wait[2] = {{nudge_, POLLIN, 0}, {socket_, POLLIN, 0}};
            if (poll(wait, 2, 100) < 0) {
                continue;
            }
            uint64_t nudges;
            ssize_t ignored = read(nudge_, &nudges, sizeof nudges);
            (void)ignored;

            // MIDI first: a block's notes reach Zyxdrasil before its sound
            size_t n;
            while ((n = notes_.take(datagram + sizeof(dawlink_head_t), DAWLINK_MIDI_MOST)) > 0) {
                dawlink_head_t h = head(DAWLINK_MIDI, (uint16_t)n, block);
                memcpy(datagram, &h, sizeof h);
                send(socket_, datagram, sizeof h + n, 0);
            }
            while (outward_.held() >= DAWLINK_FRAMES) {
                outward_.take_frames(frames, DAWLINK_FRAMES);
                dawlink_head_t h = head(DAWLINK_SOUND, DAWLINK_FRAMES, block++);
                memcpy(datagram, &h, sizeof h);
                memcpy(datagram + sizeof h, frames, sizeof frames);
                send(socket_, datagram, DAWLINK_SOUND_BYTES, 0);
            }

            ssize_t got;
            while ((got = recv(socket_, datagram, sizeof datagram, 0)) > 0) {
                dawlink_head_t h;
                memcpy(&h, datagram, sizeof h);
                if (dawlink_check(&h, (long)got) != 0 || h.what != DAWLINK_SOUND) {
                    continue;
                }
                memcpy(frames, datagram + sizeof h, sizeof frames);
                if (homeward_.free_room() >= DAWLINK_FRAMES) {
                    homeward_.put_frames(frames, DAWLINK_FRAMES);
                }
                heard_at_.store(steady_seconds());
            }
        }
    }

    FrameQueue outward_, homeward_; // the track's sound to Zyxdrasil, and Zyxdrasil's back
    MessageQueue notes_;
    std::thread thread_;
    std::atomic<bool> talking_{false};
    std::atomic<double> heard_at_{-1e9};
    size_t start_at_ = 0;
    bool sounding_ = false; // the render thread's
    int socket_ = -1, nudge_ = -1;
    uint32_t daw_rate_ = 48000;
};

} // namespace zyxdrasil
