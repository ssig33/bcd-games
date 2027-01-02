/* Portions copyright 2026 Connor Gow: code taken from https://github.com/willfaust/Madeira (pull request #227)
 * under LGPL-2.1-or-later and modified for BCD in October 2026. See THIRD-PARTY-NOTICES.md. */
/*
 * The switches of thin reservations
 *
 * This library is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 */
/* Used by virtual_ios.c; tested by tests/swift (MadeiraNtdllTests). The includer defines ULONG_PTR. */
#ifndef IOS_THIN_CONFIG_H
#define IOS_THIN_CONFIG_H

#include <stdio.h>
#include <stdlib.h>

/* Environment (the game's own file): madeira-bcd: OFF unless env.MADEIRA_THIN_RESERVE = 1 (upstream turns it on and lets 0
 * switch it off). A program that reserves 8 GB in such blocks and commits more than a head into each would meet the
 * guard, which a device with a large address space never asks of it today.
 * MADEIRA_THIN_RESERVE_MB sets the slot stride (default 64, 16-512);
 * MADEIRA_THIN_RESERVE_AFTER_GB sets how much is reserved normally first
 * (default 8). */
#define IOS_THIN_GUARD    0x100000ULL      /* 1 MB */

static int ios_thin_mode = -1;       /* -1 unread, 0 off, 1 on */
static ULONG_PTR ios_thin_stride, ios_thin_head, ios_thin_after;

static int ios_thin_config(void)
{
    const char *e;
    unsigned long mb, gb;

    if (ios_thin_mode >= 0) return ios_thin_mode;
    /* Off by default. MADEIRA_THIN_RESERVE=1 gives 1-2 GB read-write reserves a thin head once MADEIRA_THIN_RESERVE_AFTER_GB GB of them were reserved normally. */
    e = getenv( "MADEIRA_THIN_RESERVE" );
    ios_thin_mode = (e && e[0] == '1');
    mb = (e = getenv( "MADEIRA_THIN_RESERVE_MB" )) ? strtoul( e, NULL, 10 ) : 64;
    if (mb < 16) mb = 16;
    if (mb > 512) mb = 512;
    gb = (e = getenv( "MADEIRA_THIN_RESERVE_AFTER_GB" )) ? strtoul( e, NULL, 10 ) : 8;
    ios_thin_stride = (ULONG_PTR)mb << 20;
    ios_thin_head   = ios_thin_stride - IOS_THIN_GUARD;
    ios_thin_after  = (ULONG_PTR)gb << 30;
    if (ios_thin_mode)
        dprintf( 2, "[thin] on: 1-2 GB read-write reserves get a %lu MB head once %lu GB of them "
                    "were reserved normally\n", (unsigned long)(ios_thin_head >> 20), gb );
    return ios_thin_mode;
}

#endif
