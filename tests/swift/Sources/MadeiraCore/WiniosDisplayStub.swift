// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

/// GuestDisplay.configureSessionDefault publishes the virtual monitor through this C function (IOSDisplayShim.m) in the app.
func winios_display_mode_changed(_ w: Int32, _ h: Int32) {}
