#!/usr/bin/env python3
"""Checks that every localized string in the Swift sources is translated in Localizable.xcstrings.

Usage: python3 Scripts/check_localizations.py   (run from the repository root)

Korean UI strings are written as `String(localized: "...")`. The key Swift generates replaces each
interpolation with a format specifier: Int -> %lld, String -> %@. Interpolations of String values
must be listed in STRING_EXPRS (or call percentText(...)) so the expected key can be derived.
"""
import glob, json, re, sys

hangul=re.compile(r'[가-힣]')
def literals(src):
    """Top-level Swift string literals: (start, end, text, interpolations[list of (s,e) relative])."""
    i=0; n=len(src); out=[]
    while i<n:
        c=src[i]
        if src.startswith('//',i):
            j=src.find('\n',i); i = n if j<0 else j; continue
        if src.startswith('/*',i):
            j=src.find('*/',i); i = n if j<0 else j+2; continue
        if src.startswith('"""',i):
            j=src.find('"""',i+3); out.append((i,j+3,src[i:j+3],[])); i=j+3; continue
        if c=='#' and i+1<n and src[i+1]=='"':
            j=src.find('"#',i+2); out.append((i,j+2,src[i:j+2],[])); i=j+2; continue
        if c=='"':
            j=i+1; interps=[]
            while j<n:
                if src[j]=='\\' and j+1<n and src[j+1]=='(':
                    k=j+2; d=1
                    while k<n and d>0:
                        if src[k]=='(': d+=1
                        elif src[k]==')': d-=1
                        elif src[k]=='"':
                            m=k+1
                            while src[m]!='"':
                                if src[m]=='\\' and src[m+1]=='(':
                                    # nested interpolation inside nested literal
                                    dd=1; m+=2
                                    while dd>0:
                                        if src[m]=='(': dd+=1
                                        elif src[m]==')': dd-=1
                                        m+=1
                                    continue
                                if src[m]=='\\': m+=1
                                m+=1
                            k=m
                        k+=1
                    interps.append((j-i, k-i)); j=k; continue
                if src[j]=='\\': j+=2; continue
                if src[j]=='"': break
                j+=1
            out.append((i,j+1,src[i:j+1],interps)); i=j+1; continue
        i+=1
    return out

def own_text(lit, interps):
    s=lit; 
    for a,b in reversed(interps): s=s[:a]+s[b:]
    return s

STRING_EXPRS={'BadgeCatalog.all.first { $0.id == id }?.title ?? id','day.label','error.localizedDescription','name',
 'next.name','outcome.rank.rawValue','rudiment.displayName','rudiment.stickingText','beatSticking',
 'spokenSticking','levelTitle','formatDuration(seconds)','scoreText','rankText'}
def spec(e):
    if e in STRING_EXPRS or e.startswith('percentText('): return '%@'
    return '%lld'
def unescape(s):
    return s.replace('\\"','"').replace('\\n','\n').replace('\\\\','\\')
def keys(root='.'):
    files=sorted(glob.glob(root+'/Rudimo/**/*.swift',recursive=True)+glob.glob(root+'/Packages/RudimoAudio/Sources/**/*.swift',recursive=True))
    out={}
    def collect(src,name):
        for a,b,lit,interps in literals(src):
            # String(localized:) calls inside an interpolation are keys of their own.
            for x,y in interps: collect(lit[x+2:y-1],name)
            if not hangul.search(own_text(lit,interps)): continue
            if not src[max(0,a-40):a].rstrip().endswith('localized:'): continue
            body=lit[1:-1]; key=''; last=0
            for x,y in interps:
                key+=unescape(body[last:x-1]); key+=spec(lit[x+2:y-1]); last=y-1
            key+=unescape(body[last:])
            out.setdefault(key,set()).add(name)
    for f in files:
        collect(open(f).read(),f.split('/')[-1])
    return out

LANGS = ['ko', 'en', 'ja', 'zh-Hans', 'zh-Hant', 'es', 'fr', 'de', 'pt-BR', 'ru']
SPEC = re.compile(r'%(?:(\d+)\$)?(lld|@|lf|f|d)')


def specs(s):
    found = SPEC.findall(s)
    if any(p for p, _ in found):
        return [t for _, t in sorted(found, key=lambda x: int(x[0]))]
    return [t for _, t in found]


def main():
    catalog = json.load(open('Rudimo/Localizable.xcstrings', encoding='utf-8'))['strings']
    used = keys('.')
    problems = []
    for key in sorted(used):
        entry = catalog.get(key)
        if entry is None:
            problems.append(f'missing key: {key!r} ({", ".join(sorted(used[key]))})')
            continue
        for lang in LANGS:
            loc = entry.get('localizations', {}).get(lang)
            if loc is None:
                problems.append(f'[{lang}] untranslated: {key!r}')
                continue
            values = [loc['stringUnit']['value']] if 'stringUnit' in loc else \
                [v['stringUnit']['value'] for v in loc['variations']['plural'].values()]
            for value in values:
                if specs(value) != specs(key):
                    problems.append(f'[{lang}] specifier mismatch: {key!r} -> {value!r}')
    # Keys Xcode extracts from format-only text ("%lld", "TAP") are marked shouldTranslate: false.
    unused = sorted(k for k in set(catalog) - set(used) if catalog[k].get('shouldTranslate', True))
    for key in unused:
        problems.append(f'unused key (remove or ignore): {key!r}')
    if problems:
        print('\n'.join(problems))
        sys.exit(1)
    print(f'OK: {len(used)} keys, {len(LANGS)} languages')


if __name__ == '__main__':
    main()
