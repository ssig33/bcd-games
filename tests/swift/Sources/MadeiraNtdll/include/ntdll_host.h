// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

#ifndef NTDLL_HOST_H
#define NTDLL_HOST_H

#include <stddef.h>
#include <stdint.h>

/* ios_hint_storm.h. The state of one thread; `refused`: a request that can never succeed was refused; `success`: a request succeeded. */
typedef struct ios_hint_storm hint_storm;
unsigned int hint_storm_parse( const char *value );
hint_storm *hint_storm_new(void);
void hint_storm_free( hint_storm *storm );
int hint_storm_note( hint_storm *storm, int refused, int success, unsigned long long size, unsigned int limit );

/* ios_thr_isolate.h. The number of DLL names in the key's value, and whether the value lists a module. */
int thr_isolate_count( const char *value );
int thr_isolate_lists( const char *value, const char *module );

/* ios_zero_bits.h. `window`: the base of the 32-bit program's window, 0 for none. */
int zero_bits_match( uintptr_t address, uintptr_t window, uintptr_t zero_bits );

/* ios_exit_code.h: the exit code of a status, as the app builds it and as a build without WINE_IOS does. */
int exit_code( int status );
int exit_code_not_ios( int status );

/* ios_exiting_status.h. The processes inside ExitProcess, by PEB. */
typedef struct ios_exiting_table exiting_table;
exiting_table *exiting_table_new(void);
void exiting_table_free( exiting_table *table );
void exiting_record( exiting_table *table, uintptr_t peb, int code );
int exiting_find( exiting_table *table, uintptr_t peb, int *code );

/* ios_totalphys_cap.h. */
unsigned long long totalphys_cap( unsigned long long pages, long long cap_mb, unsigned long long page_size );

/* ios_va_pressure.h. `found`: what the scan returned; `fail_address`: its first refusal, with `error`. 0: none. Reads its switch once a process. */
int va_pressure_low_hole( uintptr_t found, uintptr_t fail_address, int error );

/* ios_wow_mono.h. `length`: UTF-16 units. wow_unity_plain reads its switch once a process. */
int image_path_named( const uint16_t *path, size_t length, const char *name );
int wow_unity_plain(void);

/* ios_cage_release.h: no 8 GB holdback at the start. */
int cage_boot_skip(void);

/* ios_guard_neighbour.h. `guarded`, `committed`: the 4 KB page touched; `wow`: in a 32-bit program. Reads its switch once a process. */
int guard_is_neighbour( int guarded, int committed, int wow );

/* ios_audio_period.h: the engine period and its minimum, in 100 ns units. engine_period reads its switches once a process. */
int64_t engine_period(void);
int64_t engine_min_period( int64_t period );

/* ios_jit_image_layout.h. `image`: the mapped image's headers; `offset`: the shifted image's offset in the pool. */
size_t jit_data_align_delta( const void *image, size_t image_size );
size_t jit_tramp_offset( size_t offset, size_t image_alloc, size_t data_delta );

/* ios_thin_config.h: whether thin reservations are on. Reads its switches once a process. */
int thin_config( uintptr_t *stride, uintptr_t *head, uintptr_t *after );

/* ios_env_with.h, with WINE_IOS_JIT_RX, _SIZE and _RW, which the app has as 148000000, 38000000 and 7918c00000. `env`: a Windows
 * environment block or NULL; `no_size`: the app lacks _SIZE. The new block (free it) of `length` UTF-16 units, or NULL; `added`: a bit for
 * each name. */
uint16_t *env_with_jit( const uint16_t *env, int no_size, size_t *length, unsigned int *added );

/* ios_rtcs_cap.h: whether a line of `length` bytes is written at `second`. Reads its switch once a process. */
int rtcs_admit( const char *line, unsigned int length, long long second );

/* wineserver's map_name_ios.h. `length`: bytes of UTF-16. map_name_take: whether to print now; `hits`: the entry's count, `line`: the line's number. */
size_t map_name_ascii( const uint16_t *name, size_t length, char *out, size_t size );
int map_name_take( const char *operation, const char *name, unsigned int status, unsigned int *hits, unsigned int *line );

/* win32u's ios_client_edge.h. `right`, `bottom`: the window's, which starts at `left`, `top`; the screen is 1192 by 776. */
int edge_on_fullscreen_popup( unsigned int style, unsigned int ex_style, int left, int top, int right, int bottom );

/* ios_refusals.h. */
int low_reserve_taken( unsigned int status, unsigned long wanted, unsigned int type );
int apc_context_refused( unsigned int flags );

/* ios_dualstack_opt.h: setsockopt and getsockopt of an IPPROTO_IP option; `plain`: the host's own setsockopt, without the header. */
int plain_set_option( int fd, int option, const void *value, unsigned int size );
int host_set_option( int fd, int option, const void *value, unsigned int size );
int host_get_option( int fd, int option, int *value );

#endif
