// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
//
// BCD's MIDI synthesizer built for the Mac, with a look at its private state for the tests.
// Package.swift defines BCD_SYNTH_OFFLINE, which swaps the speakers for bcd_synth_offline_render().

#include "../../../../build/ntdll-unix/bcd_midi_synth_ios.m"

#include "midi_host.h"

unsigned long ios_wow_base(void) { return 0; }

int midi_host_try_bank(const char *path) { return try_bank(path); }

static __weak id g_watched[3];

int midi_host_alive(void)
{
    int alive = 0;
    @autoreleasepool {
        for (int i = 0; i < 3; i++) if (g_watched[i]) alive++;
    }
    return alive;
}

int midi_host_watch(void)
{
    @autoreleasepool {
        pthread_mutex_lock(&g_lock);
        g_watched[0] = g_engine;
        g_watched[1] = g_synth;
        g_watched[2] = g_offline_buffer;
        pthread_mutex_unlock(&g_lock);
    }
    return midi_host_alive();
}

unsigned midi_host_message64(unsigned msg, uint64_t user, uint64_t p1, uint64_t p2)
{
    struct { int32_t send; uint16_t dev_id, msg; uint64_t p1, p2, callback; uint32_t flags; uint64_t device, instance; } notify;
    uint32_t err = 0xdead;
    struct { uint32_t dev_id, msg; uint64_t user, p1, p2; uint32_t *err; void *notify; } params = { 0, msg, user, p1, p2, &err, &notify };
    bcd_midi_out_message64(&params);
    return err;
}
