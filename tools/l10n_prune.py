"""One-off cleanup after the Sounds Good -> Sounds Great rename:
  1) MIGRATE the disclaimer entry (its KEY is the English text, which the code
     changed to 'Sounds Great…') so translations resolve again, swapping the
     brand word inside the value to the localized brand.
  2) DELETE orphaned old keys left behind by the rename/feature changes.
Safety: never deletes a key the code still uses as a tr('literal'); aborts if so."""
import re, os, sys

ROOT = os.path.join(os.path.dirname(__file__), '..', 'app', 'lib')
L10N = os.path.join(ROOT, 'l10n', 'l10n.dart')

def read_string_at(s, i):
    n = len(s); parts = []
    while i < n:
        while i < n and s[i] in ' \t\r\n': i += 1
        if i + 1 < n and s[i] == '/' and s[i+1] == '/':
            while i < n and s[i] != '\n': i += 1
            continue
        if i >= n or s[i] not in ("'", '"'): break
        q = s[i]; i += 1; buf = []
        while i < n and s[i] != q:
            if s[i] == '\\' and i + 1 < n:
                nxt = s[i+1]
                buf.append({'n':'\n','t':'\t','r':'\r','\\':'\\',"'":"'",'"':'"','$':'$'}.get(nxt, nxt))
                i += 2
            else:
                buf.append(s[i]); i += 1
        i += 1
        parts.append(''.join(buf))
    if not parts: return None, i
    return ''.join(parts), i

def used_literals():
    used = set()
    for dp, _, files in os.walk(ROOT):
        for f in files:
            if not f.endswith('.dart'): continue
            src = open(os.path.join(dp, f), encoding='utf-8').read()
            for m in re.finditer(r'\btr\s*\(', src):
                i = m.end()
                while i < len(src) and src[i] in ' \t\r\n': i += 1
                if i < len(src) and src[i] in ("'", '"'):
                    val, _ = read_string_at(src, i)
                    if val: used.add(val)
    return used

def find_map(src, name):
    m = re.search(r'_' + name + r'\s*=\s*\{', src)
    start = m.end() - 1
    depth = 0; i = start; n = len(src)
    while i < n:
        c = src[i]
        if c == '{': depth += 1
        elif c == '}':
            depth -= 1
            if depth == 0: return start, i
        elif c in ("'", '"'):
            _, i = read_string_at(src, i); continue
        i += 1
    raise RuntimeError('map end not found: ' + name)

def entries(src, a, b):
    i = a + 1; res = []
    while i < b:
        while i < b and src[i] in ' \t\r\n,': i += 1
        if i + 1 < b and src[i] == '/' and src[i+1] == '/':
            while i < b and src[i] != '\n': i += 1
            continue
        if i >= b or src[i] not in ("'", '"'): break
        ks = i
        key, j = read_string_at(src, i)
        k = j
        while k < b and src[k] in ' \t\r\n': k += 1
        assert src[k] == ':', repr(src[k:k+20])
        k += 1
        while k < b and src[k] in ' \t\r\n': k += 1
        val, j2 = read_string_at(src, k)
        e = j2
        while e < b and src[e] in ' \t\r\n': e += 1
        if e < b and src[e] == ',': e += 1
        res.append((key, val, ks, e))
        i = e
    return res

def dartstr(s):
    out = (s.replace('\\', '\\\\').replace("'", "\\'")
            .replace('\n', '\\n').replace('\t', '\\t').replace('\r', '\\r'))
    return "'" + out + "'"

NEW_BRAND = {'es': 'Suena Increíble', 'ru': 'Звучит Потрясающе', 'th': 'เสียงเยี่ยม'}

DELETE = {
  'Sounds Good', 'Welcome to Sounds Good', 'Why Sounds Good',
  "Don't have a key? Buy Sounds Good Desktop",
  'Sounds Good is your personal sound studio — create tones, music mixes, meditations, and immersive 3D audio, all on your own device. Here is what you can make and what makes it different.',
  'Sounds Good is your personal sound studio — create tones, music tracks, meditations, and immersive 3D audio, all on your own device. Here is what you can make and what makes it different.',
  'For entertainment and personal experimentation only. Sounds Good produces sounds and tones; it is not a medical device and does not diagnose, treat, cure, or prevent any condition.',
  'Frequency Playground',
  'Frequency Playground — generate binaural beats; pick a band or a preset and press play.',
  'Reference tuning',
  'My Music — import your own tracks, build playlists, and shape them: tuning (432 / 440 / 444), EQ, room space, and a tone bed underneath.',
  'Turn on Spatial mode for gentle orbiting movement, and Space for a sense of room and width.',
  'Open "Track · tune & effects" to shape the sound: reference tuning (432 / 440 / 444), EQ presets and a 6-band EQ, Space (room & width), Orbital sound, a Tone bed under the music, and Volume.',
  '432 Hz is a touch warmer and lower than the standard 440; the change applies right at the playhead.',
  'Tap Save to store a named setting — it keeps tuning, EQ, space, orbital sound, tone bed and volume together. The active setting lights up so you can see what is on.',
  'Tune your music to 432 / 444 Hz',
  'Open the room with real 3D Space + Orbital sound',
  'Saves tuning, EQ, space, orbital sound, tone bed and volume together.',
  'Manual Playground control + saved presets',
}
DISC_PREFIX = 'Sounds Good is for entertainment'

def main():
    used = used_literals()
    bad = DELETE & used
    if bad:
        print('ABORT: these are still used by code:', bad); sys.exit(1)
    src = open(L10N, encoding='utf-8').read()
    for name in ('es', 'ru', 'th'):
        a, b = find_map(src, name)
        ents = entries(src, a, b)
        kept = []
        deleted = migrated = 0
        for key, val, ks, e in ents:
            if key.startswith(DISC_PREFIX):
                newkey = key.replace('Sounds Good', 'Sounds Great')
                newval = val.replace('Sounds Good', NEW_BRAND[name])
                kept.append('  %s:\n      %s,' % (dartstr(newkey), dartstr(newval)))
                migrated += 1
            elif key in DELETE:
                deleted += 1
            else:
                kept.append('  ' + src[ks:e])
        block = '{\n' + '\n'.join(kept) + '\n}'
        src = src[:a] + block + src[b+1:]
        print(f'_{name}: kept {len(kept)}  deleted {deleted}  migrated {migrated}')
    open(L10N, 'w', encoding='utf-8').write(src)
    print('wrote', L10N)

main()
