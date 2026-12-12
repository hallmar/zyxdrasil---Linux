/*
 * bridge_client.h
 *
 * the plugin side of the bridge to norns (bridge_protocol.h): the DAW's audio and MIDI go
 * over UDP to the bridge next to norns (plugin_bridge.c), norns' audio comes back. used by
 * the plugin (linux/plugin, VST3 / CLAP / LV2).
 *
 * render thread: lock-free rings only. a network thread sends fixed blocks over UDP to
 * 127.0.0.1 and collects the answers. without norns the plugin passes audio through.
 */

#pragma once

#include <arpa/inet.h>
#include <atomic>
#include <chrono>
#include <netinet/in.h>
#include <string.h>
#include <sys/socket.h>
#include <thread>
#include <unistd.h>
#include <vector>

#include "bridge_protocol.h"

namespace {

// single producer / single consumer ring of stereo frames
class FrameRing {
  public:
    explicit FrameRing(size_t frames) : buf_(frames * NB_CHANNELS), cap_(frames) {}
    size_t available() const { return w_.load(std::memory_order_acquire) - r_.load(std::memory_order_acquire); }
    size_t space() const { return cap_ - available(); }
    void push(const float *l, const float *r, size_t n) {
        size_t w = w_.load(std::memory_order_relaxed);
        for (size_t i = 0; i < n; i++, w++) {
            size_t k = (w % cap_) * NB_CHANNELS;
            buf_[k] = l[i];
            buf_[k + 1] = r[i];
        }
        w_.store(w, std::memory_order_release);
    }
    void pop(float *l, float *r, size_t n) {
        size_t rd = r_.load(std::memory_order_relaxed);
        for (size_t i = 0; i < n; i++, rd++) {
            size_t k = (rd % cap_) * NB_CHANNELS;
            l[i] = buf_[k];
            r[i] = buf_[k + 1];
        }
        r_.store(rd, std::memory_order_release);
    }
    void clear() { r_.store(w_.load()); }

  private:
    std::vector<float> buf_;
    size_t cap_;
    std::atomic<size_t> r_{0}, w_{0};
};

// single producer / single consumer byte ring for MIDI
class ByteRing {
  public:
    size_t available() const { return w_.load(std::memory_order_acquire) - r_.load(std::memory_order_acquire); }
    void push(const uint8_t *b, size_t n) {
        if (sizeof(buf_) - available() < n) {
            return;
        }
        size_t w = w_.load(std::memory_order_relaxed);
        for (size_t i = 0; i < n; i++, w++) {
            buf_[w % sizeof(buf_)] = b[i];
        }
        w_.store(w, std::memory_order_release);
    }
    size_t pop(uint8_t *out, size_t max) {
        size_t n = available() < max ? available() : max;
        size_t rd = r_.load(std::memory_order_relaxed);
        for (size_t i = 0; i < n; i++, rd++) {
            out[i] = buf_[rd % sizeof(buf_)];
        }
        r_.store(rd, std::memory_order_release);
        return n;
    }

  private:
    uint8_t buf_[8192];
    std::atomic<size_t> r_{0}, w_{0};
};

double now_s() {
    return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

class Bridge {
  public:
    static constexpr size_t kPrime = 2 * NB_BLOCK; // output buffered before playing

    Bridge() : toNorns_(16384), fromNorns_(16384) {}
    ~Bridge() { stop(); }

    void start(double sampleRate) {
        stop();
        rate_ = (uint32_t)sampleRate;
        toNorns_.clear();
        fromNorns_.clear();
        primed_ = false;
        sock_ = socket(AF_INET, SOCK_DGRAM, 0);
        if (sock_ < 0) {
            return;
        }
        sockaddr_in addr = {};
        addr.sin_family = AF_INET;
        addr.sin_port = htons(NB_PORT);
        addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        connect(sock_, (sockaddr *)&addr, sizeof(addr));
        timeval tv = {0, 1000};
        setsockopt(sock_, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        running_ = true;
        thread_ = std::thread([this] { loop(); });
    }

    void stop() {
        if (!running_) {
            return;
        }
        running_ = false;
        thread_.join();
        nb_header_t h = {NB_MAGIC, NB_BYE, 0, 0, rate_};
        send(sock_, &h, sizeof(h), 0);
        close(sock_);
        sock_ = -1;
    }

    bool connected() const { return now_s() - lastReply_.load() < 0.5; }

    // render thread
    void midi(const uint8_t *bytes, size_t n) { midi_.push(bytes, n); }

    void process(const float *inL, const float *inR, float *outL, float *outR, size_t n) {
        if (toNorns_.space() >= n) {
            toNorns_.push(inL, inR, n);
        }
        if (!connected()) {
            // no norns: stay transparent
            if (outL != inL) memcpy(outL, inL, n * sizeof(float));
            if (outR != inR) memcpy(outR, inR, n * sizeof(float));
            primed_ = false;
            return;
        }
        if (!primed_ && fromNorns_.available() >= kPrime) {
            primed_ = true;
        }
        if (primed_ && fromNorns_.available() >= n) {
            fromNorns_.pop(outL, outR, n);
        } else {
            memset(outL, 0, n * sizeof(float));
            memset(outR, 0, n * sizeof(float));
            primed_ = false;
        }
    }

  private:
    void loop() {
        uint8_t pkt[NB_MAX_PACKET];
        float l[NB_BLOCK], r[NB_BLOCK];
        uint32_t seq = 0;
        while (running_) {
            while (toNorns_.available() >= NB_BLOCK) {
                toNorns_.pop(l, r, NB_BLOCK);
                nb_header_t h = {NB_MAGIC, NB_AUDIO, NB_BLOCK, seq++, rate_};
                memcpy(pkt, &h, sizeof(h));
                memcpy(pkt + sizeof(h), l, sizeof(l));
                memcpy(pkt + sizeof(h) + sizeof(l), r, sizeof(r));
                send(sock_, pkt, sizeof(h) + NB_AUDIO_BYTES(NB_BLOCK), 0);
            }
            size_t m = midi_.pop(pkt + sizeof(nb_header_t), NB_MAX_MIDI);
            if (m > 0) {
                nb_header_t h = {NB_MAGIC, NB_MIDI, (uint16_t)m, seq, rate_};
                memcpy(pkt, &h, sizeof(h));
                send(sock_, pkt, sizeof(h) + m, 0);
            }
            ssize_t got = recv(sock_, pkt, sizeof(pkt), 0);
            if (got == (ssize_t)(sizeof(nb_header_t) + NB_AUDIO_BYTES(NB_BLOCK))) {
                nb_header_t h;
                memcpy(&h, pkt, sizeof(h));
                if (h.magic == NB_MAGIC && h.type == NB_AUDIO && h.frames == NB_BLOCK) {
                    memcpy(l, pkt + sizeof(h), sizeof(l));
                    memcpy(r, pkt + sizeof(h) + sizeof(l), sizeof(r));
                    if (fromNorns_.space() >= NB_BLOCK) {
                        fromNorns_.push(l, r, NB_BLOCK);
                    }
                    lastReply_ = now_s();
                }
            }
        }
    }

    FrameRing toNorns_, fromNorns_;
    ByteRing midi_;
    std::thread thread_;
    std::atomic<bool> running_{false};
    std::atomic<double> lastReply_{0};
    bool primed_ = false; // render thread only
    int sock_ = -1;
    uint32_t rate_ = 48000;
};

} // namespace
