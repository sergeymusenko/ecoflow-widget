#!/usr/bin/env python3
"""Compile a gettext .po file to .mo (stdlib only, so `msgfmt` is not required).

Usage: po2mo.py input.po output.mo
"""

import ast
import struct
import sys


def parse_po(path):
    entries, cur, key = {}, {}, None

    def flush():
        if "msgid" in cur and "msgstr" in cur:
            msgid = cur["msgid"]
            if "msgctxt" in cur:
                msgid = cur["msgctxt"] + "\x04" + msgid
            entries[msgid] = cur["msgstr"]
        cur.clear()

    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            if line.startswith("msgctxt ") and "msgstr" in cur:
                flush()
            if line.startswith("msgid ") and "msgstr" in cur:
                flush()
            for k in ("msgctxt", "msgid", "msgstr"):
                if line.startswith(k + " "):
                    key = k
                    cur[k] = ast.literal_eval(line[len(k) + 1:])
                    break
            else:
                if line.startswith('"') and key:
                    cur[key] += ast.literal_eval(line)
    flush()
    return entries


def write_mo(entries, path):
    keys = sorted(entries)
    ids = [k.encode("utf-8") for k in keys]
    strs = [entries[k].encode("utf-8") for k in keys]
    n = len(keys)
    orig_tab, trans_tab = 28, 28 + n * 8
    data_start = 28 + n * 16
    blob, orig, trans = b"", [], []
    for s in ids:
        orig.append((len(s), data_start + len(blob)))
        blob += s + b"\0"
    for s in strs:
        trans.append((len(s), data_start + len(blob)))
        blob += s + b"\0"
    out = struct.pack("<7I", 0x950412DE, 0, n, orig_tab, trans_tab, 0, 0)
    out += b"".join(struct.pack("<2I", *e) for e in orig)
    out += b"".join(struct.pack("<2I", *e) for e in trans)
    with open(path, "wb") as f:
        f.write(out + blob)


if __name__ == "__main__":
    write_mo(parse_po(sys.argv[1]), sys.argv[2])
