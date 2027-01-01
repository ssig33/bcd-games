// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// Decisions of build/ntdll-unix, build/win32u-unix and build/wineserver that need nothing of the engine, built for the Mac from the headers the app uses.

#include <errno.h>
#include <netinet/in.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#include "ntdll_host.h"
#include "../../../../build/ntdll-unix/ios_hint_storm.h"
#include "../../../../build/ntdll-unix/ios_thr_isolate.h"
#include "../../../../build/ntdll-unix/ios_zero_bits.h"
#include "../../../../build/ntdll-unix/ios_exiting_status.h"
#include "../../../../build/ntdll-unix/ios_totalphys_cap.h"
#include "../../../../build/ntdll-unix/ios_va_pressure.h"
#include "../../../../build/ntdll-unix/ios_wow_mono.h"
#include "../../../../build/ntdll-unix/ios_refusals.h"
#include "../../../../build/ntdll-unix/ios_cage_release.h"
#include "../../../../build/ntdll-unix/ios_guard_neighbour.h"

typedef uintptr_t ULONG_PTR;
#include "../../../../build/ntdll-unix/ios_thin_config.h"

typedef uint16_t WCHAR;
typedef size_t SIZE_T;
#include "../../../../build/ntdll-unix/ios_env_with.h"

typedef int64_t REFERENCE_TIME;
#include "../../../../build/ntdll-unix/ios_audio_period.h"

/* the parts of winnt.h's PE headers that the layout reads, at their places in the file */
typedef struct { uint16_t e_magic, e_rest[29]; int32_t e_lfanew; } IMAGE_DOS_HEADER;
typedef struct { uint16_t Machine, NumberOfSections; uint32_t rest[3]; uint16_t SizeOfOptionalHeader, Characteristics; } IMAGE_FILE_HEADER;
typedef struct { uint32_t Signature; IMAGE_FILE_HEADER FileHeader; } IMAGE_NT_HEADERS;
typedef struct { uint8_t Name[8]; union { uint32_t VirtualSize; } Misc; uint32_t VirtualAddress, rest[5], Characteristics; } IMAGE_SECTION_HEADER;
#define IMAGE_DOS_SIGNATURE 0x5a4d
#define IMAGE_NT_SIGNATURE 0x4550
#define IMAGE_SCN_MEM_WRITE 0x80000000u
#define IMAGE_FIRST_SECTION(nt) ((const IMAGE_SECTION_HEADER *)((const char *)((nt) + 1) + (nt)->FileHeader.SizeOfOptionalHeader))
#include "../../../../build/ntdll-unix/ios_jit_image_layout.h"

/* the second the test says it is */
static long long rtcs_second;
static int rtcs_clock( struct timespec *ts ) { ts->tv_sec = rtcs_second; ts->tv_nsec = 0; return 0; }
#define clock_gettime(clock, ts) rtcs_clock( ts )
#include "../../../../build/ntdll-unix/ios_rtcs_cap.h"
#undef clock_gettime

#include "../../../../build/wineserver/map_name_ios.h"

/* winuser.h */
typedef uint32_t DWORD;
typedef struct { int32_t left, top, right, bottom; } RECT;
#define WS_POPUP 0x80000000u
#define WS_CHILD 0x40000000u
#define WS_CAPTION 0x00c00000u
#define WS_VSCROLL 0x00200000u
#define WS_HSCROLL 0x00100000u
#define WS_THICKFRAME 0x00040000u
#define WS_EX_CLIENTEDGE 0x00000200u
#include "../../../../build/win32u-unix/ios_client_edge.h"

/* once as the app builds it, once without WINE_IOS */
#define WINE_IOS 1
#include "../../../../build/ntdll-unix/ios_exit_code.h"
#undef WINE_IOS
#undef IOS_EXIT_CODE_H
#define get_unix_exit_code get_unix_exit_code_not_ios
#include "../../../../build/ntdll-unix/ios_exit_code.h"
#undef get_unix_exit_code

/* The pull request workflow runs macOS on a Linux kernel, whose IPv6 sockets take IPv4 options. It sets BCD_TEST_LINUX_SOCKETS=1, and
 * these two then refuse such an option as a Mac's kernel does. Without it, on a Mac, the refusal is the kernel's own. */
static int refused_by_mac( int fd, int level )
{
    const char *linux_sockets = getenv( "BCD_TEST_LINUX_SOCKETS" );
    struct sockaddr_storage addr;
    socklen_t len = sizeof(addr);

    if (!linux_sockets || strcmp( linux_sockets, "1" ) || level != IPPROTO_IP) return 0;
    return !getsockname( fd, (struct sockaddr *)&addr, &len ) && addr.ss_family == AF_INET6;
}

static int host_setsockopt( int fd, int level, int option, const void *value, socklen_t size )
{
    if (!refused_by_mac( fd, level )) return setsockopt( fd, level, option, value, size );
    errno = EINVAL;
    return -1;
}

static int host_getsockopt( int fd, int level, int option, void *value, socklen_t *size )
{
    if (!refused_by_mac( fd, level )) return getsockopt( fd, level, option, value, size );
    errno = EINVAL;
    return -1;
}

#define setsockopt host_setsockopt
#define getsockopt host_getsockopt
#include "../../../../build/ntdll-unix/ios_dualstack_opt.h"
#undef setsockopt
#undef getsockopt

unsigned int hint_storm_parse( const char *value ) { return ios_hint_storm_parse( value ); }
hint_storm *hint_storm_new(void) { return calloc( 1, sizeof(hint_storm) ); }
void hint_storm_free( hint_storm *storm ) { free( storm ); }

int hint_storm_note( hint_storm *storm, int refused, int success, unsigned long long size, unsigned int limit )
{
    return ios_hint_storm_note( storm, refused, success, size, limit );
}

int thr_isolate_count( const char *value )
{
    char list[IOS_THR_ISOLATE_MAX][65];

    return ios_thr_isolate_parse( value, list, IOS_THR_ISOLATE_MAX );
}

int thr_isolate_lists( const char *value, const char *module )
{
    char list[IOS_THR_ISOLATE_MAX][65];

    return ios_thr_isolate_match( module, list, ios_thr_isolate_parse( value, list, IOS_THR_ISOLATE_MAX ) );
}

int zero_bits_match( uintptr_t address, uintptr_t window, uintptr_t zero_bits ) { return ios_zero_bits_match( address, window, zero_bits ); }

int exit_code( int status ) { return get_unix_exit_code( status ); }
int exit_code_not_ios( int status ) { return get_unix_exit_code_not_ios( status ); }

exiting_table *exiting_table_new(void) { return calloc( 1, sizeof(exiting_table) ); }
void exiting_table_free( exiting_table *table ) { free( table ); }
void exiting_record( exiting_table *table, uintptr_t peb, int code ) { ios_exiting_record( table, (void *)peb, code ); }
int exiting_find( exiting_table *table, uintptr_t peb, int *code ) { return ios_exiting_find( table, (void *)peb, code ); }

unsigned long long totalphys_cap( unsigned long long pages, long long cap_mb, unsigned long long page_size )
{
    return ios_totalphys_cap( pages, cap_mb, page_size );
}

int va_pressure_low_hole( uintptr_t found, uintptr_t fail_address, int error )
{
    return ios_va_pressure_low_hole( (const void *)found, (const void *)fail_address, error );
}

int image_path_named( const uint16_t *path, size_t length, const char *name ) { return ios_image_path_named( path, length, name ); }
int wow_unity_plain(void) { return ios_wow_unity_plain(); }

int cage_boot_skip(void) { return ios_cage_boot_skip(); }
int guard_is_neighbour( int guarded, int committed, int wow ) { return ios_guard_is_neighbour( guarded, committed, wow ); }

int64_t engine_period(void) { return ios_engine_period(); }
int64_t engine_min_period( int64_t period ) { return ios_engine_min_period( period ); }

size_t jit_data_align_delta( const void *image, size_t image_size ) { return ios_jit_data_align_delta( image, image_size ); }
size_t jit_tramp_offset( size_t offset, size_t image_alloc, size_t data_delta ) { return ios_jit_tramp_offset( offset, image_alloc, data_delta ); }

int thin_config( uintptr_t *stride, uintptr_t *head, uintptr_t *after )
{
    int on = ios_thin_config();

    *stride = ios_thin_stride;
    *head = ios_thin_head;
    *after = ios_thin_after;
    return on;
}

static char *jit_value_without_size( const char *name )
{
    if (!strcmp( name, "WINE_IOS_JIT_RX" )) return "148000000";
    return strcmp( name, "WINE_IOS_JIT_RW" ) ? NULL : "7918c00000";
}

static char *jit_value( const char *name ) { return strcmp( name, "WINE_IOS_JIT_SIZE" ) ? jit_value_without_size( name ) : "38000000"; }

uint16_t *env_with_jit( const uint16_t *env, int no_size, size_t *length, unsigned int *added )
{
    static const char *const names[] = { "WINE_IOS_JIT_RX", "WINE_IOS_JIT_SIZE", "WINE_IOS_JIT_RW" };

    return ios_env_with( env, names, 3, no_size ? jit_value_without_size : jit_value, length, added );
}

int rtcs_admit( const char *line, unsigned int length, long long second )
{
    rtcs_second = second;
    return ios_rtcs_admit( line, length );
}

size_t map_name_ascii( const uint16_t *name, size_t length, char *out, size_t size ) { return ws_mapname_ascii( name, length, out, size ); }

int map_name_take( const char *operation, const char *name, unsigned int status, unsigned int *hits, unsigned int *line )
{
    return ws_mapname_take( operation, name, status, hits, line );
}

int edge_on_fullscreen_popup( unsigned int style, unsigned int ex_style, int left, int top, int right, int bottom )
{
    const RECT rect = { left, top, right, bottom };

    return ios_edge_on_fullscreen_popup( style, ex_style, &rect, 1192, 776 );
}

int low_reserve_taken( unsigned int status, unsigned long wanted, unsigned int type ) { return ios_low_reserve_taken( status, wanted, type ); }
int apc_context_refused( unsigned int flags ) { return ios_apc_context_refused( flags ); }

int plain_set_option( int fd, int option, const void *value, unsigned int size ) { return host_setsockopt( fd, IPPROTO_IP, option, value, size ); }
int host_set_option( int fd, int option, const void *value, unsigned int size ) { return ios_host_setsockopt( fd, IPPROTO_IP, option, value, size ); }

int host_get_option( int fd, int option, int *value )
{
    socklen_t len = sizeof(*value);

    return ios_host_getsockopt( fd, IPPROTO_IP, option, value, &len );
}
