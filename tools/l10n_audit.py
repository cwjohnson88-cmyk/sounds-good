"""Find tr() keys used in the app that are missing from the es/ru/th maps in
l10n.dart (i.e. strings that currently fall back to English). Output the missing
list per language so they can be translated."""
import re, os, sys

ROOT = os.path.join(os.path.dirname(__file__), '..', 'app', 'lib')
L10N = os.path.join(ROOT, 'l10n', 'l10n.dart')

def read(p): return open(p, encoding='utf-8').read()

# --- tokenize Dart string literals, supporting adjacent concatenation ---
def read_string_at(s, i):
    """If s[i] starts a (possibly concatenated) string literal, return (value, next_i).
    Else (None, i)."""
    n = len(s)
    parts = []
    while i < n:
        # skip whitespace / comments between concatenated pieces
        while i < n and s[i] in ' \t\r\n':
            i += 1
        if i + 1 < n and s[i] == '/' and s[i+1] == '/':
            while i < n and s[i] != '\n': i += 1
            continue
        if i >= n or s[i] not in ("'", '"'):
            break
        q = s[i]; i += 1; buf = []
        while i < n and s[i] != q:
            if s[i] == '\\' and i + 1 < n:
                nxt = s[i+1]
                buf.append({'n':'\n','t':'\t','r':'\r','\\':'\\',"'":"'",'"':'"','$':'$'}.get(nxt, nxt))
                i += 2
            else:
                buf.append(s[i]); i += 1
        i += 1  # closing quote
        parts.append(''.join(buf))
    if not parts:
        return None, i
    return ''.join(parts), i

# --- extract map keys from a `_xx = { ... }` block ---
def map_keys(src, name):
    m = re.search(r'_' + name + r'\s*=\s*\{', src)
    if not m: return set()
    i = m.end(); depth = 1; n = len(src)
    keys = set()
    while i < n and depth > 0:
        c = src[i]
        if c == '{': depth += 1; i += 1; continue
        if c == '}': depth -= 1; i += 1; continue
        if c in ("'", '"'):
            val, j = read_string_at(src, i)
            # this string is a KEY only if the next non-space char is ':'
            k = j
            while k < n and src[k] in ' \t\r\n': k += 1
            if k < n and src[k] == ':':
                keys.add(val)
                # skip the value
                k += 1
                while k < n and src[k] in ' \t\r\n': k += 1
                vv, j2 = read_string_at(src, k)
                i = j2 if vv is not None else k
            else:
                i = j
            continue
        i += 1
    return keys

# --- extract tr('...') keys used across the code ---
def used_keys():
    used = set()
    for dp, _, files in os.walk(ROOT):
        for f in files:
            if not f.endswith('.dart'): continue
            src = read(os.path.join(dp, f))
            for m in re.finditer(r'\btr\s*\(', src):
                i = m.end()
                while i < len(src) and src[i] in ' \t\r\n': i += 1
                if i < len(src) and src[i] in ("'", '"'):
                    val, _ = read_string_at(src, i)
                    if val: used.add(val)
    return used

src = read(L10N)
es, ru, th = map_keys(src, 'es'), map_keys(src, 'ru'), map_keys(src, 'th')
used = used_keys()
print(f"used tr() literal keys: {len(used)}")
print(f"map sizes  es={len(es)} ru={len(ru)} th={len(th)}")
import json
out = {}
for name, keys in (('es', es), ('ru', ru), ('th', th)):
    out[name] = sorted(k for k in used if k not in keys)
    print(f"MISSING in _{name}: {len(out[name])}")
with open(os.path.join(os.path.dirname(__file__), 'l10n_missing.json'), 'w', encoding='utf-8') as f:
    json.dump(out, f, ensure_ascii=False, indent=1)
print('wrote tools/l10n_missing.json')
