/* Portions copyright 2026 125hz: code taken from https://github.com/willfaust/Madeira (pull request #349)
 * under LGPL-2.1-or-later and modified for BCD in October 2026. See THIRD-PARTY-NOTICES.md. */
/*
 * The engine period the iOS audio driver reports
 *
 * This library is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 */
/* Used by audio_null_ios.c; tested by tests/swift (MadeiraNtdllTests). The includer defines REFERENCE_TIME. */
#ifndef IOS_AUDIO_PERIOD_H
#define IOS_AUDIO_PERIOD_H

#include <stdio.h>
#include <stdlib.h>

/* The shared-mode engine period, in 100 ns units. A client that keeps one period queued (IAudioClient3, a Godot 4 game)
 * must cover a whole RemoteIO slice, or every render callback empties its queue and plays silence for the rest (about 47 % of
 * the audio reached the device in the log it was found in): at least two slices of the IOBufferDuration the app asked for
 * and was granted (MADEIRA_AUDIO_IO_US, published by WineProcessBridge.m only when env.MADEIRA_AUDIO_IO_MS asks for a
 * slice), and never under 10 ms. MADEIRA_AUDIO_PERIOD_MS sets it outright (10 = as before).
 * madeira-bcd: with neither variable set (the default) this is the 10 ms it always was, and nothing is logged. */
static REFERENCE_TIME ios_engine_period(void) {
    static REFERENCE_TIME period = -1;
    if (period < 0) {
        const char *e = getenv( "MADEIRA_AUDIO_PERIOD_MS" );
        REFERENCE_TIME hns = 100000;
        double ms = e && *e ? atof( e ) : 0;
        if (ms >= 1 && ms <= 200) hns = (REFERENCE_TIME)(ms * 10000);
        else {
            const char *io = getenv( "MADEIRA_AUDIO_IO_US" );
            long long us = io ? atoll( io ) : 0;
            if (us > 0 && us * 20 > hns) hns = us * 20;
        }
        period = hns;
        if (period != 100000)
            fprintf( stderr, "[audio] engine period %.2f ms (io slice %s us)\n", period / 10000.0,
                     getenv( "MADEIRA_AUDIO_IO_US" ) ? getenv( "MADEIRA_AUDIO_IO_US" ) : "?" );
    }
    return period;
}

/* The minimum period: 5 ms with the usual 10 ms period, else the period itself. */
static REFERENCE_TIME ios_engine_min_period(REFERENCE_TIME period) {
    return period > 100000 ? period : 50000;
}

#endif
