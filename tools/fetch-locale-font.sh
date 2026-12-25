#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright 2026 thebcd69 (BCD)
# BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
# Modified for this fork 2026-12-26: the Chinese font beside the Japanese one.
#
# Fetches the font a game with a Windows language of its own gets (env.MADEIRA_GAME_LOCALE, app/Madeira/BCDJapanese.c), a SubsetOTF
# file of Adobe and Google's Noto Sans CJK (SIL Open Font License 1.1), where the Xcode project's folder reference carries it into
# the app:
#   ja  Noto Sans JP Regular (4.3 MB), into app/Madeira/fonts-ja/ (NOTICE-NotoSansJP.txt there)
#   zh  Noto Sans SC Regular (8.3 MB), into app/Madeira/fonts-zh/ (NOTICE-NotoSansSC.txt there)
# The files are never committed: they are downloaded, checked against the SHA-256 below and copied byte for byte. Madeira
# (willfaust/Madeira) bundles the same files; its commits are the second sources. The first source that answers with the right
# bytes wins.
#
#   tools/fetch-locale-font.sh ja|zh [destination folder]
#
# A copy kept in $BCD_FONT_CACHE (default ~/madeira-local/cache/fonts-ja or fonts-zh) is used when its hash is right, so a local
# build does not download it again. Without a file the app still builds and runs, without that language: the game page does not
# offer it and a line set by hand changes nothing ("[game-locale] ... is not in this build: the locale is not changed"), and every
# other game is as before. Always exits 0 unless the destination cannot be written; a warning line says what happened.
set -u
NOTO=https://raw.githubusercontent.com/notofonts/noto-cjk/f8d157532fbfaeda587e826d4cd5b21a49186f7c/Sans/SubsetOTF
MADEIRA=https://raw.githubusercontent.com/willfaust/Madeira
case "${1:-}" in
  ja) NAME=NotoSansJP-Regular.otf
      SHA256=dff723ba59d57d136764a04b9b2d03205544f7cd785a711442d6d2d085ac5073
      SIZE=4533028
      URLS=("$NOTO/JP/$NAME" "$MADEIRA/025c0ca2e59f15af653f67d59c23c7e59020b274/app/Madeira/fonts-ja/$NAME") ;;
  zh) NAME=NotoSansSC-Regular.otf
      SHA256=faa6c9df652116dde789d351359f3d7e5d2285a2b2a1f04a2d7244df706d5ea9
      SIZE=8331336
      URLS=("$NOTO/SC/$NAME" "$MADEIRA/0e6e2599b15b697257da0ea5ffd52cd7467721be/app/Madeira/fonts-zh/$NAME") ;;
  *) echo "usage: tools/fetch-locale-font.sh ja|zh [destination folder]" >&2; exit 2 ;;
esac
if [ -n "${BCD_FONT_URLS:-}" ]; then read -r -a URLS <<< "$BCD_FONT_URLS"; fi   # the host check's hook
R="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="${2:-$R/app/Madeira/fonts-$1}"
CACHE="${BCD_FONT_CACHE:-$HOME/madeira-local/cache/fonts-$1}"
mkdir -p "$DEST" || { echo "::error::fetch-locale-font: cannot write $DEST"; exit 1; }

if command -v shasum >/dev/null 2>&1; then sha() { shasum -a 256 "$1" | cut -d' ' -f1; }; else sha() { sha256sum "$1" | cut -d' ' -f1; }; fi
host() { echo "$1" | cut -d/ -f3; }
good() { [ -f "$1" ] && [ "$(wc -c < "$1" | tr -d ' ')" = "$SIZE" ] && [ "$(sha "$1")" = "$SHA256" ]; }

if good "$DEST/$NAME"; then
  echo "locale-font :: $NAME is already in place ($SIZE bytes, SHA-256 checked)"
  exit 0
fi
rm -f "$DEST/$NAME"
if good "$CACHE/$NAME"; then
  cp "$CACHE/$NAME" "$DEST/$NAME" && echo "locale-font :: $NAME copied from the cache" && exit 0
fi
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bcd-locale-font.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
for url in "${URLS[@]}"; do
  if curl -fsSL --retry 3 --retry-delay 2 --max-time 120 -o "$TMP/$NAME" "$url" 2>/dev/null && good "$TMP/$NAME"; then
    cp "$TMP/$NAME" "$DEST/$NAME" || { echo "::error::fetch-locale-font: cannot write $DEST/$NAME"; exit 1; }
    mkdir -p "$CACHE" 2>/dev/null && cp "$TMP/$NAME" "$CACHE/$NAME" 2>/dev/null
    echo "::notice::locale-font :: $NAME fetched ($SIZE bytes, SHA-256 checked) from $(host "$url")"
    exit 0
  fi
  echo "locale-font :: no usable file from $(host "$url")" >&2
done
echo "::warning::locale-font :: $NAME could not be fetched (or did not match its SHA-256): this build does not have that Windows language (the game page does not offer it); every other game is unchanged"
exit 0
