// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
//
// What the tests of BCD's MIDI output need besides bcd_midi_ios.h.

#ifndef MIDI_HOST_H
#define MIDI_HOST_H

#include "bcd_midi_ios.h"

/* The synthesizer's offline build (BCD_SYNTH_OFFLINE): `frames` frames of interleaved stereo; the frames rendered, or -1. */
int bcd_synth_offline_render(float *interleaved, uint32_t frames);
double bcd_synth_offline_footprint_mb(void);

/* 1 when the synthesizer takes the file for a sound bank. */
int midi_host_try_bank(const char *path);

/* Remembers, without keeping them, the open synthesizer's engine, audio unit node and render buffer; how many it found. */
int midi_host_watch(void);
/* How many of those still exist. */
int midi_host_alive(void);

/* mmdevapi's 64-bit argument blocks. */
struct midi_host_open_desc { uint64_t hmidi, callback, instance, dnDevNode; uint32_t streamID; uint16_t deviceID; };
struct midi_host_header {
    uint64_t lpData; uint32_t length, recorded; uint64_t user; uint32_t flags; uint64_t lpNext, reserved; uint32_t offset; uint64_t res[8];
};
/* A winmm message (MODM_*) to device 0, as mmdevapi passes it to the unix side; the driver's answer. */
unsigned midi_host_message64(unsigned msg, uint64_t user, uint64_t p1, uint64_t p2);

#endif
