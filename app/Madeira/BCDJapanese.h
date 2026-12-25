// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
// Modified for this fork 2026-12-26: Chinese beside Japanese, after Madeira commit 3e7de77f by allen.
//
//  BCDJapanese.h
//
//  Windows language for one game (env.MADEIRA_GAME_LOCALE = ja, zh-CN or zh-TW, the game page's Compatibility › Windows language;
//  unset by default; env.MADEIRA_JAPANESE = 1 is another way to write ja), after upstream Madeira's pull request #567 by
//  nekodesusan-prog and its commit 3e7de77f by allen (the code that holds their lines is BCDJapanese.c).
//
//  Japanese games, visual novels above all, keep their text in Shift-JIS (code page 932) and ask GDI for MS Gothic, MS Mincho or
//  MS UI Gothic; Chinese ones keep it in GBK (936) or Big5 (950) and ask for SimSun or PMingLiU. Wine runs them with the phone's
//  language and its code pages, so their text turns into mojibake or squares and some stop at start when a file name or a script
//  does not convert. A game that keeps its text in Unicode can still ask the code page how wide a character is: Summer Pockets
//  (Siglus, Chinese edition) drew each character on top of the last one. With a language chosen:
//    - Wine's system and user locale are that language's for the session (LC_ALL, so the ANSI and OEM code page too; an LC_ALL of
//      the same language the game's file already sets is kept) and env.MADEIRA_NLS_EXTRA = 1 serves the code page's table from the
//      bundle's nls/extra folder; both go back to what they were when the session ends;
//    - a font of the language, the bundle's fonts-ja/NotoSansJP-Regular.otf or fonts-zh/NotoSansSC-Regular.otf (Noto Sans JP and
//      SC, SIL OFL 1.1; put there at build time), is linked into C:\windows\Fonts, and the language's Windows font names are mapped
//      onto it in HKCU\Software\Wine\Fonts\Replacements (a replacement only applies while no real font of that name is installed).
//  The prefix holds the link and the names only while a game with the language runs: the next session without it takes both back
//  before the wineserver reads the registry (a marker file in the prefix says there is something to take back), and with them the
//  copy of user.reg made before the first change (user.reg.bcd-japanese-bak), so every other game starts with the prefix as it was.
//  Without the marker and without a language nothing is read or written (one stat).
//  A build without a language's font (its fetch failed) does not have that language: the game page hides it, and a line set by hand
//  changes nothing but a [game-locale] line in the log.
//  The locale replaces a LC_ALL the game's file or its list row sets (some rows set en_US.UTF-8 for a game that does not start
//  otherwise) for that session; the setting's note says so.
//  Pure C, compiled by tests/host/check-japanese-locale.py.

#ifndef BCD_JAPANESE_H
#define BCD_JAPANESE_H

/* The language this session runs with, "ja", "zh-CN" or "zh-TW", or NULL to follow the device: MADEIRA_GAME_LOCALE (any other value
 * is NULL), else MADEIRA_JAPANESE (only "1" counts), each from the environment, else from bcd.cfg or the game's own file
 * ($MADEIRA_CFG_GAME, which wins). */
const char *bcd_game_locale(void);

/* 1 when `resources` (the bundle's resource folder) holds the font of the language `id`, a non-empty file: the language exists in
 * this build only then. */
int bcd_game_locale_font_in(const char *id, const char *resources);

/* Before the wineserver reads the registry (madeira_seed_prefix_if_needed, while no server runs). With a language (and its font in
 * the bundle): takes back the other language's font, links the font and maps the names in user.reg, after writing the marker; with
 * NULL, or no font in the bundle: takes back what a session with a language left (the names, the link, the copy of user.reg), when
 * the marker is there. `resources` is the bundle's resource folder. Logs [game-locale] lines through `say` (may be NULL). Returns
 * the number of font names written (a language) or taken back (none). */
int bcd_game_locale_prefix(const char *prefix, const char *resources, const char *id, void (*say)(const char *fmt, ...));

/* After the game's own env lines are exported, before Wine starts: with a language and its font in `resources`, LC_ALL (unless
 * already of that language), LANG and MADEIRA_NLS_EXTRA, remembering the values they replace; otherwise nothing. Writes one
 * [game-locale] line to log_fd (-1: none). */
void bcd_game_locale_session_env(const char *id, const char *resources, int log_fd);

/* When the session ends: LC_ALL and LANG get the values they had before bcd_game_locale_session_env changed them (unset when they
 * had none) and MADEIRA_GAME_LOCALE and MADEIRA_JAPANESE are unset, so a later game of this app run starts without them. */
void bcd_game_locale_session_end(void);

#endif
