/* Portions copyright 2026 125hz: code taken from https://github.com/willfaust/Madeira (pull request #516, commit 0a2e6ed) under
 * LGPL-2.1-or-later. See THIRD-PARTY-NOTICES.md. */
/*
 * Where an image and its x18 trampolines lie in their pool allocation
 *
 * This library is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 */
/* Used by virtual_ios.c; tested by tests/swift (MadeiraNtdllTests). The includer has the PE headers' types (winnt.h). */
#ifndef IOS_JIT_IMAGE_LAYOUT_H
#define IOS_JIT_IMAGE_LAYOUT_H

#include <stddef.h>

/* ml141 TASK #34 THE REAL FIX — remove the .text/.data page sharing.
 *
 * PE sections are 4KB-aligned but iOS hardware pages are 16KB, so a writable
 * section routinely begins part-way into a page whose earlier bytes are the
 * TAIL OF .text. The RW mprotect that makes .data writable then strips EXECUTE
 * from that page of live code, permanently (mprotect drops it from
 * max_protection on blessed memory). That is task #34: one dead page per
 * module, always 64KB-aligned, fatal only when execution finally reaches it —
 * which is why CEF dies in libarm64ecfex's JIT emitters and Thumper never does.
 *
 * ml141 first tried skipping the shared page (round the RW range UP). That did
 * remove every BORN NON-EXEC page, but a .data STXR into the now-read-only
 * shared page killed steam.exe after 61 unix calls — the SIGBUS store emulator
 * does not cover store-exclusive. Neither side can lose the page.
 *
 * So don't arbitrate: eliminate the overlap. Shift the copy's pool offset so
 * the first writable section lands exactly on a 16KB boundary. Everything below
 * it is RX either way, so .text being page-misaligned costs nothing, and no
 * page is ever both code and data. The shift is a deterministic function of the
 * image, so every copy of a DLL still gets an identical layout — the
 * precondition the .text-sharing/tramp-fold work depends on. */
static size_t ios_jit_data_align_delta( const void *image_base, size_t image_size )
{
    const IMAGE_DOS_HEADER *dos = image_base;
    const IMAGE_NT_HEADERS *nt;
    const IMAGE_SECTION_HEADER *sec;
    unsigned int first_w = 0;
    unsigned i;

    if (!image_base || image_size < 0x1000) return 0;
    if (dos->e_magic != IMAGE_DOS_SIGNATURE) return 0;
    nt = (const IMAGE_NT_HEADERS *)((const char *)image_base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE) return 0;
    sec = IMAGE_FIRST_SECTION( nt );
    for (i = 0; i < nt->FileHeader.NumberOfSections; i++)
        if ((sec[i].Characteristics & IMAGE_SCN_MEM_WRITE) && sec[i].Misc.VirtualSize &&
            (!first_w || sec[i].VirtualAddress < first_w))
            first_w = sec[i].VirtualAddress;
    if (!first_w) return 0;
    return (0x4000 - (first_w & 0x3fff)) & 0x3fff;
}

/* Where an image's x18 trampolines start in its pool allocation. With a .data
 * shift the image starts data_delta into the allocation, and its last 16 KB page
 * can hold .data, which the pool maps without exec. Trampolines right behind the
 * image (offset + image_alloc) shared that page, and the first patched
 * instruction faulted (BUS EXEC in JIT .data, mprotect RX refused):
 * vkd3d-proton's d3d12.dll. The child copy put them data_delta past the end of
 * its allocation. They start on the 16 KB page after the image, which the
 * allocation's extra page (allocated whenever data_delta is) leaves room for.
 * `offset` is the shifted image offset. */
static size_t ios_jit_tramp_offset( size_t offset, size_t image_alloc, size_t data_delta )
{
    return data_delta ? offset - data_delta + image_alloc + 0x4000 : offset + image_alloc;
}

#endif
