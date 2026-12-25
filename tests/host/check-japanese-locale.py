#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
# Copyright 2026 thebcd69 (BCD)
# BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
# Modified for this fork 2026-12-26: the Chinese locales, with the cases of Madeira's check-game-locale.py (commit 3e7de77f, by allen).
"""The Windows language of one game (env.MADEIRA_GAME_LOCALE = ja, zh-CN or zh-TW, or env.MADEIRA_JAPANESE = 1; upstream Madeira #567
by nekodesusan-prog and 3e7de77f by allen, in BCD's form: app/Madeira/BCDJapanese.c). Off by default; a game without the line must find the prefix and its environment exactly as before.
"""
from pathlib import Path
import hashlib
import os
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile

R = Path(__file__).resolve().parents[2]
APP = R / "app/Madeira"
failures = []


def check(what, cond, detail=""):
    print(("PASS: " if cond else "FAIL: ") + what + (("\n      " + str(detail)[:2000]) if detail and not cond else ""))
    if not cond:
        failures.append(what)


SHA = "dff723ba59d57d136764a04b9b2d03205544f7cd785a711442d6d2d085ac5073"
SIZE = 4533028
FAMILY = "Noto Sans JP"

# ---- 1. the C code on the host
cc = os.environ.get("CC") or shutil.which("clang") or shutil.which("cc")
HARNESS = r'''
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "BCDJapanese.h"
static void say(const char *fmt, ...) { va_list a; va_start(a, fmt); vprintf(fmt, a); va_end(a); printf("\n"); }
static void show(const char *n) { const char *v = getenv(n); printf("%s=%s\n", n, v ? v : "(unset)"); }
/* 0: no language, 1: ja, else the language */
static const char *id(const char *a) { return !strcmp(a, "0") ? NULL : !strcmp(a, "1") ? "ja" : a; }
int main(int argc, char **argv)
{
    if (!strcmp(argv[1], "on")) { const char *l = bcd_game_locale(); printf("on=%s\n", l ? l : "0"); return 0; }
    if (!strcmp(argv[1], "prefix")) { int n = bcd_game_locale_prefix(argv[2], argc > 4 ? argv[4] : NULL, id(argv[3]), say); printf("n=%d\n", n); return 0; }
    if (!strcmp(argv[1], "env")) {
        bcd_game_locale_session_env(id(argv[2]), argc > 3 ? argv[3] : NULL, 1);
        show("LC_ALL"); show("LANG"); show("MADEIRA_NLS_EXTRA");
        bcd_game_locale_session_end();
        printf("--end\n");
        show("LC_ALL"); show("LANG"); show("MADEIRA_JAPANESE"); show("MADEIRA_GAME_LOCALE");
        return 0;
    }
    return 2;
}
'''
if not cc:
    print("SKIP: no C compiler for the compiled part")
else:
    with tempfile.TemporaryDirectory(prefix="bcd-japanese-") as t:
        t = Path(t)
        (t / "h.c").write_text(HARNESS)
        exe = t / "h"
        b = subprocess.run([cc, "-O1", "-Wall", "-Wno-unused-function", f"-I{APP}", "-o", str(exe), str(t / "h.c"), str(APP / "BCDJapanese.c")],
                           capture_output=True, text=True)
        check("BCDJapanese.c compiles on the host", b.returncode == 0, b.stderr[-2000:])
        if b.returncode == 0:
            base = {k: v for k, v in os.environ.items() if k not in ("MADEIRA_JAPANESE", "MADEIRA_GAME_LOCALE", "MADEIRA_CFG_GAME", "MADEIRA_DOCS_DIR", "LC_ALL",
                                                                    "LANG", "MADEIRA_NLS_EXTRA", "CFFIXED_USER_HOME")}
            docs = t / "docs"
            docs.mkdir()
            base["MADEIRA_DOCS_DIR"] = str(docs)

            def run(*args, **env):
                e = dict(base)
                for k, v in env.items():
                    if v is None:
                        e.pop(k, None)
                    else:
                        e[k] = v
                r = subprocess.run([str(exe), *map(str, args)], capture_output=True, text=True, env=e, timeout=60)
                return r.stdout

            # which values turn it on
            check("unset everywhere: off", run("on") == "on=0\n")
            check("MADEIRA_JAPANESE=1: on; 0, true and 2: off",
                  run("on", MADEIRA_JAPANESE="1") == "on=ja\n" and all(run("on", MADEIRA_JAPANESE=v) == "on=0\n" for v in ("0", "true", "2")))
            (docs / "bcd.cfg").write_text("env.MADEIRA_JAPANESE = 1\n")
            game = t / "game.cfg"
            game.write_text("env.MADEIRA_JAPANESE = 0\n")
            check("bcd.cfg's line turns it on; the game's own file wins; the environment wins over both",
                  run("on") == "on=ja\n" and run("on", MADEIRA_CFG_GAME=str(game)) == "on=0\n"
                  and run("on", MADEIRA_CFG_GAME=str(game), MADEIRA_JAPANESE="1") == "on=ja\n")
            (docs / "bcd.cfg").unlink()
            game.write_text("# a game\nenv.MADEIRA_JAPANESE = 1\n")
            check("the game's own line alone turns it on", run("on", MADEIRA_CFG_GAME=str(game)) == "on=ja\n")

            def both(ja, locale):
                (docs / "bcd.cfg").write_text(f"env.MADEIRA_JAPANESE = {ja}\nenv.MADEIRA_GAME_LOCALE = {locale}\n")
                out = run("on")
                (docs / "bcd.cfg").unlink()
                return out
            check("MADEIRA_GAME_LOCALE: ja, zh-CN and zh-TW in any case; anything else is no language",
                  [run("on", MADEIRA_GAME_LOCALE=v) for v in ("ja", "ZH-cn", "zh-TW", "0", "fr")]
                  == ["on=ja\n", "on=zh-CN\n", "on=zh-TW\n", "on=0\n", "on=0\n"])
            check("MADEIRA_GAME_LOCALE wins over MADEIRA_JAPANESE, 0 included", both("1", "zh-TW") == "on=zh-TW\n" and both("1", "0") == "on=0\n")

            # a scratch prefix from the app's template
            with tarfile.open(APP / "prefix-template.tar.gz") as tf:
                member = next(m for m in tf.getmembers() if m.name.endswith("user.reg"))
                template = tf.extractfile(member).read()
            pfx = t / "prefix"
            (pfx / "drive_c/windows/Fonts").mkdir(parents=True)
            (pfx / "user.reg").write_bytes(template)
            res = t / "bundle1"
            (res / "fonts-ja").mkdir(parents=True)
            (res / "fonts-ja/NotoSansJP-Regular.otf").write_bytes(b"OTTO-not-a-real-font")
            font = pfx / "drive_c/windows/Fonts/NotoSansJP-Regular.otf"
            reg = pfx / "user.reg"
            marker = pfx / ".bcd-japanese"

            def listing():
                return sorted(str(p.relative_to(pfx)) for p in pfx.rglob("*"))

            before = listing()
            out = run("prefix", pfx, 0, res)
            check("off without the marker: nothing is said, made or changed", out == "n=0\n" and listing() == before
                  and reg.read_bytes() == template, out)
            out = run("prefix", pfx, 1, res)
            text = reg.read_text()
            sec = text[text.find("[Software\\\\Wine\\\\Fonts\\\\Replacements]"):]
            sec = sec[:sec.find("\n\n")] if "\n\n" in sec else sec
            names = [line for line in sec.splitlines()[1:] if line.endswith(f'="{FAMILY}"')]
            check("on: 17 Japanese font names mapped onto Noto Sans JP in the template's own Replacements section, under its #time line",
                  "n=17\n" in out and len(names) == 17 and '"MS Gothic"="Noto Sans JP"' in names
                  and '"\\xff2d\\xff33 \\x30b4\\x30b7\\x30c3\\x30af"="Noto Sans JP"' in names and text.count("Fonts\\\\Replacements]") == 1
                  and sec.splitlines()[1].startswith("#time=") and sec.splitlines()[2] == '"MS Gothic"="Noto Sans JP"'
                  and '"Arial"="Tahoma"' in sec, out)
            check("on: the marker, the link into the bundle's fonts-ja, the one-time backup",
                  marker.is_file() and font.is_symlink() and os.readlink(font) == str(res / "fonts-ja/NotoSansJP-Regular.otf")
                  and (pfx / "user.reg.bcd-japanese-bak").read_bytes() == template)
            snap = reg.read_bytes()
            out = run("prefix", pfx, 1, res)
            check("on again: nothing more is written", "n=0\n" in out and reg.read_bytes() == snap and os.readlink(font).startswith(str(res)), out)
            res2 = t / "bundle2"
            shutil.copytree(res, res2)
            out = run("prefix", pfx, 1, res2)
            check("an app update (another bundle path) relinks the font", os.readlink(font) == str(res2 / "fonts-ja/NotoSansJP-Regular.otf")
                  and reg.read_bytes() == snap, out)
            out = run("prefix", pfx, 0, res2)
            check("off after it: the names, the section, the link, the backup and the marker go; user.reg is the template again, byte for byte",
                  "n=17\n" in out and reg.read_bytes() == template and not font.exists() and not font.is_symlink() and not marker.exists()
                  and not (pfx / "user.reg.bcd-japanese-bak").exists() and listing() == before, out)
            out = run("prefix", pfx, 0, res2)
            check("the next start without the switch reads nothing (no marker)", out == "n=0\n")

            # a player's own replacement values (in the template's section, as regedit would write them)
            assert '"serif"="Tahoma"\n' in template.decode()
            own = template.decode().replace('"serif"="Tahoma"\n', '"serif"="Tahoma"\n"Wingdings"="Winedings"\n"MS Gothic"="My Gothic"\n', 1)
            reg.write_text(own)
            out = run("prefix", pfx, 1, res2)
            text = reg.read_text()
            check("with a player's values: 16 names added, the player's MS Gothic kept",
                  "n=16\n" in out and text.count("Fonts\\\\Replacements]") == 1 and '"MS Gothic"="My Gothic"' in text
                  and '"MS Gothic"="Noto Sans JP"' not in text and '"Wingdings"="Winedings"' in text, out)
            out = run("prefix", pfx, 0, res2)
            check("off: only BCD's 16 go, the player's values stay", "n=16\n" in out and reg.read_text() == own, out)

            # a prefix whose user.reg has no Replacements section: BCD's own section, emptied and taken away again
            bare = template.decode()
            i = bare.index("[Software\\\\Wine\\\\Fonts\\\\Replacements]")
            j = bare.find("\n[", i + 1)
            bare = (bare[:i] + (bare[j + 1:] if j >= 0 else "")).rstrip("\n") + "\n"
            reg.write_text(bare)
            out = run("prefix", pfx, 1, res2)
            check("no Replacements section: one is made with the 17 names", "n=17\n" in out and reg.read_text().count("Fonts\\\\Replacements]") == 1, out)
            out = run("prefix", pfx, 0, res2)
            check("... and taken away again: user.reg as it was, byte for byte", "n=17\n" in out and reg.read_text() == bare, out)

            # a take-back whose write fails keeps the marker and the backup (the next start tries again); an empty user.reg
            reg.write_bytes(template)
            out = run("prefix", pfx, 1, res2)
            blocker = pfx / "user.reg.bcd-tmp"
            blocker.mkdir()   # the rename's temporary file cannot be made
            out = run("prefix", pfx, 0, res2)
            check("a take-back whose user.reg write fails keeps the marker and the backup, and says so",
                  "could NOT be written" in out and marker.is_file() and (pfx / "user.reg.bcd-japanese-bak").is_file()
                  and '"MS Gothic"="Noto Sans JP"' in reg.read_text(), out)
            blocker.rmdir()
            out = run("prefix", pfx, 0, res2)
            check("... and the next start takes everything back", "n=17\n" in out and reg.read_bytes() == template and not marker.exists()
                  and not (pfx / "user.reg.bcd-japanese-bak").exists() and listing() == before, out)
            marker.write_text("left by a Japanese session\n")
            reg.write_bytes(b"")
            out = run("prefix", pfx, 0, res2)
            check("an empty user.reg has nothing to take back: the marker goes, no write error", "n=0\n" in out and not marker.exists()
                  and "could NOT" not in out and reg.read_bytes() == b"", out)

            # a game's own font file of that name, and a build without the font
            reg.write_bytes(template)
            font.write_bytes(b"the game's own copy")
            out = run("prefix", pfx, 1, res2)
            check("a font file of the game's own of that name is left alone (the names still map)", "left as it is" in out and not font.is_symlink()
                  and font.read_bytes() == b"the game's own copy" and "n=17\n" in out, out)
            out = run("prefix", pfx, 0, res2)
            check("... and stays when the switch is off again", font.read_bytes() == b"the game's own copy" and reg.read_bytes() == template, out)
            font.unlink()
            empty = t / "bundle3"
            empty.mkdir()
            out = run("prefix", pfx, 1, empty)
            check("a build without BCD's font: no names, no link, no marker, and it says so",
                  "n=0\n" in out and "is not in this build: the Windows language is not changed for this session" in out
                  and reg.read_bytes() == template and not font.is_symlink() and not marker.exists(), out)
            run("prefix", pfx, 1, res2)
            check("(a Japanese session with the font, for the next case)", marker.is_file() and font.is_symlink())
            out = run("prefix", pfx, 1, empty)
            check("the switch on in a build without the font takes back what a session with the font left",
                  "is not in this build" in out and "n=17\n" in out and reg.read_bytes() == template and not font.is_symlink()
                  and not font.exists() and not marker.exists() and not (pfx / "user.reg.bcd-japanese-bak").exists(), out)

            # the session's locale
            out = run("env", 1, res, MADEIRA_JAPANESE="1")
            check("on: LC_ALL and LANG ja_JP.UTF-8, MADEIRA_NLS_EXTRA=1; at the end LC_ALL, LANG and MADEIRA_JAPANESE unset",
                  out.split("--end\n")[0].endswith("LC_ALL=ja_JP.UTF-8\nLANG=ja_JP.UTF-8\nMADEIRA_NLS_EXTRA=1\n")
                  and out.split("--end\n")[1] == "LC_ALL=(unset)\nLANG=(unset)\nMADEIRA_JAPANESE=(unset)\nMADEIRA_GAME_LOCALE=(unset)\n", out)
            out = run("env", 1, res, LC_ALL="en_US.UTF-8", LANG="tr_TR.UTF-8")
            check("an English LC_ALL of the game's file is replaced for the session and put back after it, LANG too",
                  "LC_ALL=ja_JP.UTF-8\nLANG=ja_JP.UTF-8" in out and out.split("--end\n")[1].startswith("LC_ALL=en_US.UTF-8\nLANG=tr_TR.UTF-8\n"), out)
            out = run("env", 1, res, LC_ALL="ja_JP.SJIS")
            check("a Japanese LC_ALL of the game's own is kept", "LC_ALL=ja_JP.SJIS\nLANG=ja_JP.SJIS" in out
                  and out.split("--end\n")[1].startswith("LC_ALL=ja_JP.SJIS\nLANG=(unset)\n"), out)
            out = run("env", 0, res, LC_ALL="en_US.UTF-8")
            check("off: the environment is not touched", out.startswith("LC_ALL=en_US.UTF-8\nLANG=(unset)\nMADEIRA_NLS_EXTRA=(unset)\n")
                  and "[game-locale]" not in out, out)
            out = run("env", 1, empty, LC_ALL="en_US.UTF-8", MADEIRA_JAPANESE="1")
            check("on in a build without the font: the environment is not touched and the log says why",
                  out.startswith("[game-locale] ja is chosen, but fonts-ja/NotoSansJP-Regular.otf is not in this build: the locale is not changed\n"
                                 "LC_ALL=en_US.UTF-8\nLANG=(unset)\nMADEIRA_NLS_EXTRA=(unset)\n"), out)

            # the Chinese locales: one font, their own LC_ALL and code page, the same take-back
            (res2 / "fonts-zh").mkdir()
            (res2 / "fonts-zh/NotoSansSC-Regular.otf").write_bytes(b"OTTO-not-a-real-font")
            zhfont = pfx / "drive_c/windows/Fonts/NotoSansSC-Regular.otf"
            for loc, page, keep, other in (("zh-CN", 936, "zh_SG.UTF-8", "zh_TW.UTF-8"), ("zh-TW", 950, "zh_HK.UTF-8", "zh_CN.UTF-8")):
                lc = loc.replace("-", "_") + ".UTF-8"
                out = run("env", loc, res2, LC_ALL="en_US.UTF-8", MADEIRA_GAME_LOCALE=loc)
                check(f"{loc}: LC_ALL and LANG {lc}, code page {page}, the extra tables; all put back at the end",
                      f"code page {page}\nLC_ALL={lc}\nLANG={lc}\nMADEIRA_NLS_EXTRA=1\n" in out
                      and out.split("--end\n")[1] == "LC_ALL=en_US.UTF-8\nLANG=(unset)\nMADEIRA_JAPANESE=(unset)\nMADEIRA_GAME_LOCALE=(unset)\n", out)
                check(f"{loc}: {keep} of the game's own is kept, {other} is not",
                      f"LC_ALL={keep}\n" in run("env", loc, res2, LC_ALL=keep) and f"LC_ALL={lc}\n" in run("env", loc, res2, LC_ALL=other))
                check(f"{loc}: the bundle has code page {page}", (APP / f"nls/extra/c_{page}.nls").is_file())
                reg.write_bytes(template)
                out = run("prefix", pfx, loc, res2)
                text = reg.read_text()
                check(f"{loc}: 27 Chinese font names mapped onto Noto Sans SC, the font linked", "n=27\n" in out and zhfont.is_symlink()
                      and text.count('"="Noto Sans SC"') == 27 and '"SimSun"="Noto Sans SC"' in text
                      and '"\\x5fae\\x8f6f\\x96c5\\x9ed1"="Noto Sans SC"' in text and '"\\x65b0\\x7d30\\x660e\\x9ad4"="Noto Sans SC"' in text, out)
                out = run("prefix", pfx, 0, res2)
                check(f"{loc}: off after it, the prefix is as it was, byte for byte", "n=27\n" in out and reg.read_bytes() == template
                      and listing() == before, out)
            run("prefix", pfx, 1, res2)
            out = run("prefix", pfx, "zh-CN", res2)
            check("Chinese after Japanese: the Japanese font and names go, the Chinese ones come", "n=27\n" in out and zhfont.is_symlink()
                  and not font.is_symlink() and "Noto Sans JP" not in reg.read_text(), out)
            out = run("prefix", pfx, 0, res2)
            check("... and off after both, the prefix is as it was, byte for byte", reg.read_bytes() == template and listing() == before, out)
            out = run("prefix", pfx, "zh-CN", res)
            check("Chinese in a build with the Japanese font only: nothing changes and it says so", "n=0\n" in out
                  and "fonts-zh/NotoSansSC-Regular.otf is not in this build" in out and listing() == before, out)

# ---- 2. the fetch script and the fonts themselves
FONTS = [("ja", "NotoSansJP-Regular.otf", SHA, SIZE, FAMILY),
         ("zh", "NotoSansSC-Regular.otf", "faa6c9df652116dde789d351359f3d7e5d2285a2b2a1f04a2d7244df706d5ea9", 8331336, "Noto Sans SC")]
FETCH = str(R / "tools/fetch-locale-font.sh")
for lang, name, sha, size, family in FONTS:
    real = APP / f"fonts-{lang}" / name
    with tempfile.TemporaryDirectory(prefix="bcd-fetch-locale-font-") as t:
        t = Path(t)
        (t / "wrong.otf").write_bytes(b"not the font")
        env = dict(os.environ, BCD_FONT_CACHE=str(t / "cache"), BCD_FONT_URLS=f"file://{t}/wrong.otf file://{t}/missing.otf")
        r = subprocess.run(["bash", FETCH, lang, str(t / "dest")], capture_output=True, text=True, env=env)
        check(f"{lang}: fetch: a wrong file is refused (exit 0, a warning, nothing written)", r.returncode == 0 and "::warning::" in r.stdout
              and not (t / "dest" / name).exists(), r.stdout + r.stderr)
        if not real.is_file():
            print(f"SKIP: {name} is not on this machine (tools/fetch-locale-font.sh {lang}): its own checks did not run")
            continue
        env["BCD_FONT_URLS"] = f"file://{t}/wrong.otf file://{real}"
        r = subprocess.run(["bash", FETCH, lang, str(t / "dest2")], capture_output=True, text=True, env=env)
        check(f"{lang}: fetch: the right file is copied and cached", r.returncode == 0 and (t / "dest2" / name).read_bytes() == real.read_bytes()
              and (t / "cache" / name).is_file(), r.stdout + r.stderr)
        data = real.read_bytes()
        check(f"{lang}: the font is the pinned file", hashlib.sha256(data).hexdigest() == sha and len(data) == size)
        n = struct.unpack(">H", data[4:6])[0]
        tabs = {}
        for i in range(n):
            tag, _cs, off, ln = struct.unpack(">4sIII", data[12 + 16 * i:28 + 16 * i])
            tabs[tag] = (off, ln)
        off, _ = tabs[b"name"]
        _fmt, cnt, so = struct.unpack(">HHH", data[off:off + 6])
        families = set()
        for i in range(cnt):
            p, _e, _l, nid, ln, o = struct.unpack(">HHHHHH", data[off + 6 + 12 * i:off + 18 + 12 * i])
            if p == 3 and nid == 1:
                families.add(data[off + so + o:off + so + o + ln].decode("utf-16-be"))
        check(f"{lang}: its family name is the one the replacements name", families == {family}, families)

print("FAILED: Windows language" if failures else "PASS: Windows language")
sys.exit(1 if failures else 0)
