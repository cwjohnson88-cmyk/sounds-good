"""Merge the subagent translations (tools/l10n_<lang>_done.json) into the _es/_ru/_th
maps in app/lib/l10n/l10n.dart. Escapes Dart single-quoted strings safely and
skips any key already present (avoids duplicate-key compile errors)."""
import json, os, re

HERE = os.path.dirname(__file__)
L10N = os.path.join(HERE, '..', 'app', 'lib', 'l10n', 'l10n.dart')

def dart_str(s: str) -> str:
    s = s.replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$')
    s = s.replace('\n', '\\n').replace('\r', '')
    return "'" + s + "'"

# locate `_<name> = {` ... matching `}` ; return (insert_pos, block_text)
def map_span(src, name):
    m = re.search(r'_' + name + r'\s*=\s*\{', src)
    if not m: raise SystemExit(f'map _{name} not found')
    i = m.end(); depth = 1
    while i < len(src) and depth:
        if src[i] == '{': depth += 1
        elif src[i] == '}': depth -= 1
        i += 1
    close = i - 1            # index of the matching '}'
    return close, src[m.end():close]

for lang in ('es', 'ru', 'th'):
    done = json.load(open(os.path.join(HERE, f'l10n_{lang}_done.json'), encoding='utf-8'))
    src = open(L10N, encoding='utf-8').read()
    close, block = map_span(src, lang)
    added, skipped = [], []
    lines = []
    for en, tr in done.items():
        # already present? (key string appears followed by ':')
        if re.search(re.escape("'" + en.replace("\\", "\\\\").replace("'", "\\'")) + r"'\s*:", block) \
           or (dart_str(en) + ':') in block.replace(' ', ''):
            skipped.append(en); continue
        lines.append(f"  {dart_str(en)}: {dart_str(tr)},")
        added.append(en)
    if lines:
        ins = '\n'.join(lines) + '\n'
        src = src[:close] + ins + src[close:]
        open(L10N, 'w', encoding='utf-8', newline='').write(src)
    print(f"_{lang}: added {len(added)}, skipped(existing) {len(skipped)}")
    if skipped: print('   skipped:', skipped[:5], '...' if len(skipped) > 5 else '')
print('done')
