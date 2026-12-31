/*
 * Which [map-name] lines the server prints, and the name in them
 *
 * This library is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 */
/* Used by mapping_ios.c; tested by tests/swift (MadeiraNtdllTests). */
#ifndef MAP_NAME_IOS_H
#define MAP_NAME_IOS_H

#include <stddef.h>

#define WS_MAPNAME_KEYS  160
#define WS_MAPNAME_LINES 160

static struct { unsigned long long key; unsigned int hits; } ws_mapname_tab[WS_MAPNAME_KEYS];
static unsigned int ws_mapname_lines;

/* `str`/`len`: the name as the server has it (UTF-16, `len` in BYTES). Printable ASCII, '?' for the rest; the last
 * `cap - 1` characters when it is longer. Returns the number of characters written. */
static size_t ws_mapname_ascii( const unsigned short *str, size_t len, char *out, size_t cap )
{
    size_t n = len / sizeof(unsigned short), from = 0, i, k = 0;

    if (!cap) return 0;
    if (n > cap - 1) from = n - (cap - 1);
    for (i = from; i < n; i++)
        out[k++] = (str[i] >= 0x20 && str[i] < 0x7f) ? (char)str[i] : '?';
    out[k] = 0;
    return k;
}

/* 1 when this (operation, name, status) is to be printed now; *hits is its count, *line the line number. */
static int ws_mapname_take( const char *op, const char *name, unsigned int err, unsigned int *hits, unsigned int *line )
{
    unsigned long long key = 14695981039346656037ULL;
    unsigned int i, start, n, l;
    const char *c;

    for (c = op; *c; c++) key = (key ^ (unsigned char)*c) * 1099511628211ULL;
    for (c = name; *c; c++) key = (key ^ (unsigned char)*c) * 1099511628211ULL;
    key = (key ^ err) * 1099511628211ULL;
    key |= 1;
    start = (unsigned int)(key % WS_MAPNAME_KEYS);
    for (i = 0; i < WS_MAPNAME_KEYS; i++)
    {
        unsigned int s = (start + i) % WS_MAPNAME_KEYS;
        unsigned long long cur = __atomic_load_n( &ws_mapname_tab[s].key, __ATOMIC_RELAXED );

        if (!cur && __atomic_compare_exchange_n( &ws_mapname_tab[s].key, &cur, key, 0, __ATOMIC_RELAXED,
                                                 __ATOMIC_RELAXED )) cur = key;
        if (cur != key) continue;
        n = __atomic_add_fetch( &ws_mapname_tab[s].hits, 1, __ATOMIC_RELAXED );
        *hits = n;
        if (n > 16 || (n & (n - 1)) != 0) return 0;
        l = __atomic_fetch_add( &ws_mapname_lines, 1, __ATOMIC_RELAXED );
        *line = l + 1;
        return l < WS_MAPNAME_LINES;
    }
    return 0;   /* the table is full of other kinds */
}

#endif
