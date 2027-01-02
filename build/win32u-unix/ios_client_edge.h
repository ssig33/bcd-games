/* Portions copyright 2026 Wade: code taken from https://github.com/willfaust/Madeira (pull request #790, commit 87555dc) under
 * LGPL-2.1-or-later. See THIRD-PARTY-NOTICES.md. */
/*
 * The sunken edge of a fullscreen swapchain window
 *
 * This library is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 */
/* Used by defwnd_ios.c; tested by tests/swift (MadeiraNtdllTests). The includer has winuser.h's RECT and window styles. */
#ifndef IOS_CLIENT_EDGE_H
#define IOS_CLIENT_EDGE_H

/* WARRIORS OROCHI 4 leaves a sunken edge on its fullscreen popup. The Metal layer
 * follows the client rect, exposing GDI's bright bottom and right edges. Keep the
 * whole screen as the client for this layout without changing the stored style.
 * `rect`: the window's, less its frame; the caller asks whether a swapchain presents into the window. */
static int ios_edge_on_fullscreen_popup( DWORD style, DWORD ex_style, const RECT *rect, int screen_width, int screen_height )
{
    return ex_style == WS_EX_CLIENTEDGE &&
           (style & (WS_POPUP | WS_CHILD | WS_CAPTION | WS_THICKFRAME | WS_HSCROLL | WS_VSCROLL)) == WS_POPUP &&
           !rect->left && !rect->top && rect->right == screen_width && rect->bottom == screen_height;
}

#endif
