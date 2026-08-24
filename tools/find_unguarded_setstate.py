"""Find setState()/context uses that happen AFTER an await inside the same
function body, with no `mounted` check in between.

That combination is the classic Flutter "setState() called after dispose()"
crash: the widget can be torn down during the await, and the continuation then
touches dead state. Scans brace-balanced function bodies so an await in one
method cannot leak into the next.
"""
import re, os, sys

ROOT = r'C:\Users\cwjoh\Claude\sounds-good\app\lib'
FUNC = re.compile(r'\b(?:Future<[^>]*>|void)\s+_?\w+\s*\([^;{]*\)\s*(?:async\s*)?\{')

def bodies(src):
    """Yield (start_line, body_text) for each brace-balanced function body."""
    for m in FUNC.finditer(src):
        i = src.index('{', m.start())
        depth, j = 0, i
        while j < len(src):
            if src[j] == '{': depth += 1
            elif src[j] == '}':
                depth -= 1
                if depth == 0: break
            j += 1
        yield src[:m.start()].count('\n') + 1, src[i:j + 1]

hits = []
for dirpath, _, files in os.walk(ROOT):
    for fn in files:
        if not fn.endswith('.dart'):
            continue
        path = os.path.join(dirpath, fn)
        rel = os.path.relpath(path, ROOT).replace('\\', '/')
        src = open(path, encoding='utf-8', errors='replace').read()
        for start, body in bodies(src):
            lines = body.split('\n')
            seen_await = False
            for k, line in enumerate(lines):
                stripped = line.strip()
                if stripped.startswith('//'):
                    continue
                # A guard resets the risk for what follows.
                if 'mounted' in stripped:
                    seen_await = False
                    continue
                if re.search(r'\bawait\b', stripped):
                    seen_await = True
                    # an await and a setState on the SAME line: the setState
                    # runs before the await completes, so it is not at risk
                    if 'setState(' in stripped and stripped.index('setState(') < stripped.index('await'):
                        pass
                    continue
                if seen_await and re.search(r'\bsetState\s*\(', stripped):
                    hits.append((rel, start + k, stripped[:95]))

print(f'unguarded setState-after-await sites: {len(hits)}\n')
for f, ln, txt in hits:
    print(f'  {f}:{ln}\n      {txt}')
