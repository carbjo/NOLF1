#!/usr/bin/env python3
# ----------------------------------------------------------------------- //
#
# audit.py -- WHAT DOES THE GAME ASK FOR THAT THE PORT NEVER ANSWERS?
#
# WHY THIS EXISTS
#
#   Every waterfall stood still for months. The level files said "Pan 0 2000",
#   the port read that string, and no line of code ever used it. Nothing failed,
#   nothing was logged; a person had to walk up to one. A whole class of bugs
#   has that shape -- the data or the game asks, the engine says nothing -- and
#   that class can be found by comparing two lists instead of by playing.
#
# WHAT IT COMPARES
#
#   1. DATA    every surface flag, surface effect, texture command and object
#              class in every shipped level (auditlevels.cpp), against the ones
#              the port's source names.
#   2. RUNS    every level loaded headless, collecting the engine calls the
#              game made that are still stubs (the LTSTUB census, ltstub.h),
#              and the special effects the server sent that never reached the
#              client (sfx:, from LT_MSGTRACE).
#   3. CODE    engine calls and SDK constants the game's source uses that the
#              engine's source does not have. Covers what a run at the start
#              of a level cannot reach.
#   4. SETTINGS (with --nolfsrc) console variables the original engine had and
#              the port never reads.
#
# WHAT IT CANNOT FIND
#
#   ⚠️ Something implemented WRONGLY. It sees only silence. A finding is also
#   not a bug yet: some calls did nothing useful in the original either. That
#   is what the triage file is for.
#
# TRIAGE   harness/audit_triage.txt, one finding a line:
#
#       <id>  <todo|ignore>  <why>
#
#   `ignore` hides a finding (with its reason on record), `todo` lists it as a
#   confirmed gap. Anything not in the file is NEW and comes first. An entry
#   whose finding has gone is reported as stale, so the file cannot rot.
#   An <id> may end in `*` for a whole group; an exact line wins over it.
#
# USAGE
#   audit.py [--jobs N] [--updates N] [--only TEXT] [--no-runs]
#            [--app DIR] [--data DIR] [--out DIR] [--nolfsrc DIR]
#
#     --app      the folder with nolf1 and libnolfobject.dylib
#                (default: $NOLF_BIN's, else the newest Release build)
#     --data     the game data  (default: $NOLF_GAME_DIR, else the launcher's)
#     --out      where the report goes  (default: run/audit, not in git)
#     --nolfsrc  a clone of the nolfsrc project, for the settings check
#
#   ⚠️ The runs need the `nolf1` scheme, not the launcher you play with: NOLF1.app
#   has no headless game in it. Build it once, and again when the engine changes:
#
#     xcodebuild -project NOLF1.xcodeproj -scheme nolf1 -configuration Release \
#                -derivedDataPath run/build CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual \
#                DEVELOPMENT_TEAM= build
#
#   The runs use a scratch folder each: no save or setting of yours is touched.
#
# ----------------------------------------------------------------------- //

import argparse, collections, concurrent.futures, glob, os, re, shutil, subprocess, sys, tempfile, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
HOME = os.path.expanduser('~')

Finding = collections.namedtuple('Finding', 'id what worlds uses example')


# ---- source ------------------------------------------------------------- //

def strip_comments(s):
    """Blank out comments, keep strings and line numbers."""
    def f(m):
        t = m.group(0)
        return re.sub(r'[^\n]', ' ', t) if t[0] == '/' else t
    return re.sub(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'', f, s, flags=re.S)


def read_tree(rel, exts, skip=()):
    out = {}
    for p in glob.glob(os.path.join(ROOT, rel, '**', '*'), recursive=True):
        r = os.path.relpath(p, ROOT)
        if p.endswith(exts) and os.path.isfile(p) and not any(k in r for k in skip):
            out[r] = strip_comments(open(p, encoding='latin-1').read())
    return out


def braces(s, i):
    """The {...} block that opens at or after i."""
    a = s.find('{', i)
    d = 0
    for m in re.compile(r'"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'|[{}]').finditer(s, a):
        d += {'{': 1, '}': -1}.get(m.group(0), 0)
        if d == 0:
            return s[a:m.end()]
    return s[a:]


class Source:
    def __init__(self):
        # ⚠️ libs/ is third-party and Monolith's own shared code; generated
        # stubs name everything by construction. Neither answers anything.
        self.engine = read_tree('engine', ('.cpp', '.mm', '.h', '.c'),
                                ('skeleton_generated', 'engine/libs/', 'engine/generated/', 'engine/compat/'))
        self.game = read_tree('NOLF', ('.cpp', '.h'))
        self.sdk = read_tree('LT2/sdk/inc', ('.h',))
        self.stubs = strip_comments(open(os.path.join(ROOT, 'engine/skeleton/skeleton_generated.h'),
                                         encoding='latin-1').read())
        self.comments = {f: open(os.path.join(ROOT, f), encoding='latin-1').read() for f in self.engine}
        self.all_engine = '\n'.join(self.engine.values())
        self.literals = {m.lower() for m in re.findall(r'"((?:\\.|[^"\\\n])*)"', self.all_engine)}

    def says(self, word):
        """Does engine code compare with this word (any case)?"""
        w = word.lower()
        return any(l == w or l.startswith((w + ' ', w + '%')) for l in self.literals)


# ---- 1. the data --------------------------------------------------------- //

# Bits as LithTech names them. A name is only a label here: whether the port
# reads a bit is decided from its source, below.
SURF_NAMES = {0x1: 'SOLID', 0x2: 'NONEXISTENT', 0x4: 'INVISIBLE', 0x8: 'TRANSPARENT', 0x10: 'SKY', 0x20: 'BRIGHT',
              0x40: 'FLATSHADE', 0x80: 'LIGHTMAP', 0x100: 'NOSUBDIV', 0x8000: 'PANNINGSKY', 0x80000: 'ADDITIVE'}


def build_dumper(work):
    exe = os.path.join(work, 'auditlevels')
    inc = ['engine/compat', 'engine/compat/include-shims', 'LT2/sdk/inc', 'LT2/lithshared/incs',
           'LT2/lithshared/mfcstub', 'engine/kernel/io', 'engine/kernel/record', 'engine/kernel/tex', 'engine/world']
    src = ['harness/auditlevels.cpp', 'engine/world/ltworld.cpp', 'engine/world/ltworldvis.cpp',
           'engine/kernel/tex/ltdtx.cpp', 'engine/kernel/io/ltrezfile.cpp', 'engine/kernel/io/ltfilemgr.cpp',
           'engine/kernel/io/ltfilestream.cpp', 'engine/kernel/record/ltrecord.cpp']
    # The engine's own flags -- see the same list in enginetests.sh.
    defs = 'NO_PRAGMA_LIBS _NOLFBUILD _REZFILE _FINAL NDEBUG _LITHTECH_ _LITHTECH2 STRICT _CLIENTBUILD'.split()
    subprocess.run(['clang++', '-std=c++17', '-fdeclspec', '-Wno-everything', '-O2'] + ['-D' + d for d in defs] +
                   ['-I' + i for i in inc] + ['-o', exe] + src, cwd=ROOT, check=True)
    return exe


def read_data(exe, dirs, out):
    """[(kind, key, world, count, example)]"""
    p = subprocess.run([exe] + dirs, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, check=True)
    text = p.stdout.decode('latin-1')
    with open(os.path.join(out, 'levels.tsv'), 'w') as f:
        f.write(text)
    rows = [l.split('\t') for l in text.splitlines()]
    return [(r[0], r[1], r[2], int(r[3]), r[4]) for r in rows if len(r) == 5]


def audit_data(rows, src):
    by = {}
    for kind, key, world, n, ex in rows:
        w, t, e = by.get((kind, key), (set(), 0, None))
        if world != '-':
            w.add(world)
            e = e or '%s: %s' % (short(world), ex)
        by[(kind, key)] = (w, t + n, e or ex)

    world_src = '\n'.join(s for f, s in src.engine.items() if f.startswith('engine/world/'))
    read_bits = {1 << int(b) for b in re.findall(r'k?SURF_\w+\s*=\s*\(?1u?\s*<<\s*(\d+)', world_src)}

    out = []
    for (kind, key), (worlds, n, ex) in by.items():
        if kind == 'surfflag' and int(key, 16) not in read_bits:
            what = 'surface flag %s%s is set on drawn polygons, never read' % (
                key, ' (%s)' % SURF_NAMES[int(key, 16)] if int(key, 16) in SURF_NAMES else '')
        elif kind == 'effect' and not src.says(key):
            what = 'surface effect "%s" is never acted on' % key
        elif kind == 'texcmd' and not src.says(key):
            what = 'texture command "%s" is never read' % key
        elif kind == 'badtex':
            what = 'texture the port cannot load'
        elif kind == 'badworld':
            what = 'level the port cannot load'
        elif kind == 'missing':
            what = 'file named by a level, not in the game data'
        else:
            continue
        out.append(Finding('%s:%s' % (kind, key.replace(' ', '_')), what, worlds, n, ex))
    return out


# ---- 2. the runs --------------------------------------------------------- //

def run_level(world, app, data, updates, out):
    """Loads one level headless: (world, problem or None, stubs, implemented
    calls, Win32 stubs, classes the server could not make, effects dropped)."""
    tag = re.sub(r'[^A-Za-z0-9]+', '_', world)
    rec, log = (os.path.join(out, 'runs', tag + e) for e in ('.rec', '.log'))
    env = {k: v for k, v in os.environ.items() if not k.startswith('LT_')}
    env.update(NOLF_GAME_DIR=data, NOLF_SERVER=os.path.join(app, 'libnolfobject.dylib'),
               LT_STUB_QUIET='1', LT_REALTIME='0', LT_METAL='1', LT_SCREEN='320x240', LT_MSGTRACE='1',
               LT_RECORD=rec, LT_UPDATES=str(updates), LT_CONSOLE='Record "%s" demo' % world,
               # Walk, jump, crouch and fire a little: a call only a moving
               # player reaches is still one the game makes.
               LT_KEYHOLD='87,150,260;32,180,190;17,210,240;1,270,300')
    if os.path.exists(rec):
        os.remove(rec)
    # ⚠️ A FOLDER OF ITS OWN: the game writes Save/ into the one it runs in.
    cwd = tempfile.mkdtemp(prefix='nolf_audit.')
    problem = None
    try:
        with open(log, 'wb') as f:
            rc = subprocess.run([os.path.join(app, 'nolf1')], cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                                stdout=f, stderr=subprocess.STDOUT, timeout=90).returncode
        if rc:
            problem = 'exit code %d' % rc
    except subprocess.TimeoutExpired:
        problem = 'still running after 90 s'
    finally:
        shutil.rmtree(cwd, ignore_errors=True)
    text = open(log, encoding='latin-1').read()
    lines = open(rec, encoding='latin-1').read().splitlines() if os.path.exists(rec) else []
    if not problem and (not lines or lines[-1] != '# end'):
        problem = 'the run record does not end cleanly'
    if not problem and 'client is in the world' not in text:
        problem = 'the client never entered the level'
    stub = {l.split(None, 1)[1] for l in lines if l.startswith('stub ')}
    impl = {l.split(None, 1)[1] for l in lines if l.startswith('impl ')}
    compat = set(re.findall(r'\[LTCOMPAT\] UNIMPLEMENTED: (\w+)', text))
    # ⚠️ Asked of the RUN, not of the source: the AI classes are made by macros
    # (AIUtils.h) and no search finds their names.
    classes = set(re.findall(r'\[SRVOBJ\] no class "([^"]+)"', text))
    # An effect nobody received draws nothing and says nothing.
    sfx = set(re.findall(r'\[MSG\] sfx \(\w+\) +id (\d+) .*DROPPED', text))
    return world, problem, stub, impl, compat, classes, sfx


def run_levels(worlds, app, data, updates, jobs, out):
    os.makedirs(os.path.join(out, 'runs'), exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(jobs) as ex:
        return list(ex.map(lambda w: run_level(w, app, data, updates, out), worlds))


def sfx_names():
    text = open(os.path.join(ROOT, 'NOLF', 'Shared', 'SFXMsgIds.h'), encoding='latin-1').read()
    return {n: name for name, n in re.findall(r'^#define\s+(SFX_\w+_ID)\s+(\d+)', text, re.M)}


def audit_runs(results, calls):
    w = collections.defaultdict(set)
    names = sfx_names()
    out = []
    for world, problem, stub, _, compat, classes, sfx in results:
        if problem:
            out.append(Finding('run:' + world, 'the headless run failed: ' + problem, {world}, 1, ''))
        for s in stub:
            w['call:' + s].add(world)
        for s in compat:
            w['win32:' + s].add(world)
        for s in classes:
            w['class:' + s].add(world)
        for s in sfx:
            w['sfx:' + names.get(s, s)].add(world)
    for k, worlds in w.items():
        kind, name = k.split(':', 1)
        sites = calls.get(name, [])
        what = {'call': 'the game calls it, the port has no code for it',
                'win32': 'Windows call with no code behind it',
                'class': 'object placed in the level, its class does not exist',
                'sfx': 'the server sends this effect, the client never gets it'}[kind]
        out.append(Finding(k, what, worlds, len(sites), sites[0] if sites else ''))
    return out


# ---- 3. the code --------------------------------------------------------- //

def side(f):
    return 'server' if '/server/' in f else 'client'


def stubbed_methods(src):
    """{'ILTServer::Random': {'server'}} -- methods whose stub nothing replaces,
    and in which half of the port; and the ones no half has."""
    names = collections.defaultdict(set)
    for i, n in re.findall(r'LTSTUB\("(ILT\w+)::(\w+)"\)', src.stubs):
        names[i].add(n)

    # Pointers filled in from outside the class: `p->GetObjectPos = ...` where
    # p was declared an ILTClient*.
    filled = set()
    for f, s in src.engine.items():
        types = {(v, t) for t, v in re.findall(r'\b(ILT\w+)\s*\*\s*(\w+)', s)}
        for v, n in set(re.findall(r'\b(\w+)\s*->\s*(\w+)\s*=(?!=)', s)):
            filled |= {(t, n, side(f)) for w, t in types if w == v}

    out, halves = {}, collections.defaultdict(set)
    for f, s in src.engine.items():
        for m in re.finditer(r'\bclass\s+\w+\s*:\s*public\s+LTStub_(ILT\w+)', s):
            body, half = braces(s, m.end()), side(f)
            halves[m.group(1)].add(half)
            for n in names[m.group(1)]:
                if (m.group(1), n, half) in filled:
                    continue
                # Replaced either way the skeleton allows: the function pointer
                # assigned, or the virtual overridden.
                r = re.search(r'\b%s\s*=(?!=)|[\w>&*]\s*[ *&]%s\s*\([^;{}]*\)\s*(?:const\s*)?(?:override\s*)?\{' % (n, n), body)
                if not r or ('{' in r.group(0) and 'LTSTUB(' in braces(body, r.end() - 1)):
                    out.setdefault('%s::%s' % (m.group(1), n), set()).add(half)
    # A call finished in one half only is still a gap in the other.
    whole = {k for k, h in out.items() if h == halves[k.split('::')[0]]}
    return out, whole


def game_calls(src):
    """{'ILTServer::Random': ['NOLF/...cpp:569', ...]} by the pointer's type."""
    types = collections.defaultdict(set)            # variable -> interfaces
    for s in list(src.game.values()) + list(src.sdk.values()):
        for t, v in re.findall(r'\b(ILT\w+)\s*\*\s*(\w+)', s):
            types[v].add(t)
    types['Common()'].add('ILTCommon')
    out = collections.defaultdict(list)
    for f, s in sorted(src.game.items()):
        # ILTCSBase is what client and server share: which one it is depends on
        # the DLL the file is in.
        base = ['ILTServer'] if '/ObjectDLL/' in f else ['ILTClient'] if '/ClientShellDLL/' in f else ['ILTClient', 'ILTServer']
        for m in re.finditer(r'\b(Common\(\)|\w+)\s*->\s*([A-Z]\w+)\s*\(', s):
            for t in types.get(m.group(1), ()):
                for i in base if t == 'ILTCSBase' else [t]:
                    out['%s::%s' % (i, m.group(2))].append('%s:%d' % (f, s.count('\n', 0, m.start()) + 1))
    return out


def audit_calls(stubbed, calls, reached):
    out = []
    for n, half in stubbed.items():
        # A stub in the client's half matters only to the client's code.
        dirs = {'client': 'NOLF/ObjectDLL/', 'server': 'NOLF/ClientShellDLL/'}
        sites = [c for c in calls.get(n, []) if len(half) == 2 or not c.startswith(dirs[min(half)])]
        if sites and n not in reached:
            out.append(Finding('call:' + n, 'still a stub (%s), not reached in the runs' % '+'.join(sorted(half)),
                               set(), len(sites), sites[0]))
    return out


def norm(s):
    return re.sub(r'^k(?=[A-Z_])', '', s).replace('_', '').lower()


# ⚠️ ONLY WHAT ASKS THE ENGINE TO DO SOMETHING. The SDK also names editor
# metadata (PF_, CF_HIDDEN...), sizes, maths and result codes; an engine that
# never writes those names is missing nothing, and they were 70 of 160 lines.
ASKS = ('FLAG_', 'FLAG2_', 'PLAYSOUND_', 'NETFLAG_', 'GLOBALPAN_', 'SETDIMS_', 'LTBLEND_', 'LTOP_',
        'OT_', 'LTEVENT_', 'MID_', 'SS_', 'CIF_', 'PORTAL_', 'LOADWORLD_', 'SAVEOBJECTS_', 'CLEARSCREEN_',
        'FLIPSCREEN_', 'PLAYBACK_', 'LIGHTANIMFRAME_', 'STC_')


def audit_constants(src):
    """SDK flags the game passes that no engine code names."""
    wanted = {}
    for f, s in src.sdk.items():
        for n in re.findall(r'^[ \t]*#define[ \t]+(\w+)[ \t]+\(?\s*(?:1\s*<<|0x[0-9A-Fa-f]+|\d+)', s, re.M):
            wanted[n] = f
        for e in re.findall(r'\benum\b[^;{]*\{([^}]*)\}', s):
            for n in re.findall(r'\b([A-Z][A-Z0-9]*_[A-Z0-9_]+)\b', e):
                wanted[n] = f
    have = {norm(w) for w in set(re.findall(r'\b\w+\b', src.all_engine))}
    uses = collections.defaultdict(list)
    for g, s in sorted(src.game.items()):
        for i, l in enumerate(s.split('\n'), 1):
            if not re.match(r'\s*#\s*define', l):
                for w in re.findall(r'\b[A-Z]\w*_\w+\b', l):
                    if w in wanted:
                        uses[w].append('%s:%d' % (g, i))
    out = []
    for n, f in wanted.items():
        if norm(n) in have or not n.startswith(ASKS):
            continue
        sites = uses.get(n)
        if sites:
            # The code may test the bit by number and say its name beside it.
            note = next((' (named in a comment, %s)' % g for g, raw in src.comments.items() if re.search(r'\b%s\b' % n, raw)), '')
            out.append(Finding('const:' + n, 'the game uses it, no engine code names it' + note, set(), len(sites), sites[0]))
    return out


# ---- 4. the settings ----------------------------------------------------- //

def audit_settings(src, nolfsrc, data):
    names, renderer = {}, set()
    p = os.path.join(nolfsrc, 'src/modern/render/docs/mac-cvars.txt')
    for n in re.findall(r"name=\S+ '([^']+)'", open(p, encoding='latin-1').read()):
        names[n.lower()] = n
        renderer.add(n.lower())
    section = ''
    for l in open(os.path.join(nolfsrc, 'docs/VARIABLES.md'), encoding='utf-8'):
        section = l[3:].strip() if l.startswith('## ') else section
        # The other sections are the game's own variables or do nothing.
        if l.startswith('| `') and section in ('Display and window', 'Rendering', 'Sound and music', 'Input'):
            for n in re.findall(r'`(\w+)`', l.split('|')[1]):
                names.setdefault(n.lower(), n)

    # Only a variable somebody SETS: the game's code, or a file it ships.
    game = '\n'.join(src.game.values())
    used = collections.defaultdict(list)
    for m in re.finditer(r'"([^"\n]*)"', game):
        w = m.group(1).strip().split(' ')[0].lstrip('+').lower()
        if w in names:
            used[w].append("the game's code")
    for d in data.split(':'):
        for f in glob.glob(os.path.join(d, '*.cfg')):
            for w in re.findall(r'^\s*"?(\w+)"?\s+"', open(f, encoding='latin-1').read(), re.M):
                if w.lower() in names:
                    used[w.lower()].append(os.path.basename(f))
    out = []
    for w, where in used.items():
        # The game reads some of these itself (MouseSensitivity...) and needs
        # nothing from the engine for them -- unless the renderer read them too.
        own = w not in renderer and re.search(
            r'(?i)(?:GetConsole(?:Int|Float|String|Var)|\.Init)\s*\([^;"]*"%s"' % re.escape(w), game)
        if not src.says(w) and not own:
            out.append(Finding('setting:' + names[w], 'the original engine has it, the port never reads it', set(),
                               len(where), ', '.join(sorted(set(where)))))
    return out


# ---- the report ---------------------------------------------------------- //

def short(w):
    return w.replace('WORLDS\\', '').replace('.DAT', '')


def campaign(worlds):
    return [w for w in worlds if '\\MULTI\\' not in w]


def read_triage(path):
    out = {}
    if os.path.exists(path):
        for i, l in enumerate(open(path, encoding='utf-8'), 1):
            if not l.strip() or l.startswith('#'):
                continue
            p = l.split(None, 2)
            if len(p) < 3 or p[1] not in ('todo', 'ignore'):
                sys.exit('%s:%d: expected "<id> <todo|ignore> <why>"' % (path, i))
            out[p[0]] = (p[1], p[2].strip())
    return out


def apply_patterns(triage, ids):
    """Gives every id a `*` line covers that line's verdict. A pattern that
    covers nothing stays, and is reported as stale."""
    for pat in [t for t in triage if t.endswith('*')]:
        hit = [i for i in ids if i.startswith(pat[:-1])]
        for i in hit:
            triage.setdefault(i, triage[pat])
        if hit:
            del triage[pat]


def table(f, items, why=None):
    f.write('| Finding | What | Campaign levels | Multiplayer | Uses | Example |%s\n' % (' Why |' if why else ''))
    f.write('|---|---|--:|--:|--:|---|%s\n' % ('---|' if why else ''))
    for x in items:
        c = len(campaign(x.worlds))
        cells = ['`%s`' % x.id, x.what, str(c or ''), str(len(x.worlds) - c or ''), str(x.uses), x.example[:90]]
        if why:
            cells.append(why[x.id][1])
        f.write('| ' + ' | '.join(s.replace('|', '\\|') for s in cells) + ' |\n')
    f.write('\n')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--app')
    ap.add_argument('--data', default=os.environ.get('NOLF_GAME_DIR') or HOME + '/Library/Application Support/NOLF1/Game Data')
    ap.add_argument('--out', default=os.path.join(ROOT, 'run', 'audit'))
    ap.add_argument('--nolfsrc')
    ap.add_argument('--jobs', type=int, default=max(1, (os.cpu_count() or 2) // 2))
    ap.add_argument('--updates', type=int, default=400)
    ap.add_argument('--only', help='run only the levels whose name contains this')
    ap.add_argument('--no-runs', action='store_true')
    a = ap.parse_args()
    a.out = os.path.abspath(a.out)
    os.makedirs(a.out, exist_ok=True)

    if not a.app and not a.no_runs:
        env = os.environ.get('NOLF_BIN')
        found = [env] if env else sorted(
            glob.glob(HOME + '/Library/Developer/Xcode/DerivedData/NOLF1-*/Build/Products/Release/nolf1') +
            glob.glob(ROOT + '/run/build/Build/Products/Release/nolf1'), key=os.path.getmtime)
        if not found:
            sys.exit('audit.py: no headless build found. Make one, or pass --no-runs:\n'
                     '  cd "%s" && xcodebuild -project NOLF1.xcodeproj -scheme nolf1 -configuration Release '
                     '-derivedDataPath run/build CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build' % ROOT)
        a.app = os.path.dirname(found[-1])
    notes = []
    if a.app:
        for n in ('nolf1', 'libnolfobject.dylib'):
            if not os.path.exists(os.path.join(a.app, n)):
                sys.exit('audit.py: no %s in %s' % (n, a.app))
        # ⚠️ An old build answers for old source. Say so rather than guess.
        built = os.path.getmtime(os.path.join(a.app, 'nolf1'))
        newer = [f for f in glob.glob(ROOT + '/engine/**/*.*', recursive=True) if os.path.getmtime(f) > built]
        if newer:
            notes.append('The build in `%s` is OLDER than %d engine source files: the runs may list calls that are '
                         'implemented by now.' % (a.app, len(newer)))

    t0 = time.time()
    work = tempfile.mkdtemp(prefix='nolf_auditbuild.')
    try:
        src = Source()
        rows = read_data(build_dumper(work), a.data.split(':'), a.out)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    worlds = sorted({r[2] for r in rows if r[0] == 'world'})
    findings = audit_data(rows, src)
    print('data: %d levels read, %d findings (%.0f s)' % (len(worlds), len(findings), time.time() - t0), flush=True)

    calls, (stubbed, whole) = game_calls(src), stubbed_methods(src)
    results = []
    if a.app and not a.no_runs:
        todo = [w for w in worlds if not a.only or a.only.lower() in w.lower()]
        results = run_levels(todo, a.app, a.data, a.updates, a.jobs, a.out)
        findings += audit_runs(results, calls)
        bad = [r for r in results if r[1]]
        print('runs: %d levels, %d failed (%.0f s)' % (len(results), len(bad), time.time() - t0), flush=True)
    reached = set().union(*[r[2] for r in results]) if results else set()
    ran_ok = set().union(*[r[3] for r in results]) if results else set()
    findings += audit_calls(stubbed, calls, reached) + audit_constants(src)
    if a.nolfsrc:
        findings += audit_settings(src, a.nolfsrc, a.data)
    else:
        notes.append('Settings were not checked: that needs `--nolfsrc`.')

    # ⚠️ THE AUDIT CHECKS ITSELF. The code scan and the runs answer the same
    # question about every call a run reached; where they disagree, one of them
    # is wrong, and a wrong scan would send somebody to fix working code.
    wrong = sorted((ran_ok - reached) & whole)
    unseen = sorted(n for n in reached if '::' in n and n not in stubbed)
    agree = len((ran_ok | reached)) - len(wrong) - len(unseen)

    triage = read_triage(os.path.join(HERE, 'audit_triage.txt'))
    findings.sort(key=lambda x: (-len(campaign(x.worlds)), -len(x.worlds), -x.uses, x.id))
    ids = {x.id for x in findings}
    apply_patterns(triage, ids)
    new = [x for x in findings if x.id not in triage]
    todo = [x for x in findings if triage.get(x.id, ('',))[0] == 'todo']
    ignored = [x for x in findings if triage.get(x.id, ('',))[0] == 'ignore']
    # A partial audit cannot tell that a finding has gone.
    stale = [i for i in triage if i not in ids] if results and not a.only and a.nolfsrc else []

    path = os.path.join(a.out, 'report.md')
    data_kinds = ('surfflag', 'effect', 'texcmd', 'badtex', 'badworld', 'class', 'run', 'call', 'win32', 'sfx')
    with open(path, 'w') as f:
        f.write('# Audit: what the game asks for and the port never answers\n\n')
        f.write('%d levels read, %d run. %d confirmed gaps, %d new findings, %d ignored with a reason.\n\n' % (
            len(worlds), len(results), len(todo), len(new), len(ignored)))
        for n in notes:
            f.write('> ⚠️ %s\n\n' % n)
        f.write('Ranked by how many campaign levels are affected. A new finding is a lead, not a bug yet.\n\n')
        f.write('## Confirmed gaps\n\n')
        table(f, todo, triage)
        f.write('## New: seen in the levels or in the runs\n\n')
        table(f, [x for x in new if x.id.split(':')[0] in data_kinds and (x.worlds or not x.id.startswith('call:'))])
        for title, kind in (('calls the runs did not reach', 'call'), ('SDK constants', 'const'), ('settings', 'setting'),
                            ('files missing from the game data', 'missing')):
            items = [x for x in new if x.id.startswith(kind + ':') and (kind != 'call' or not x.worlds)]
            if items:
                f.write('## New: %s\n\n' % title)
                table(f, items)
        f.write('## Ignored\n\n')
        table(f, ignored, triage)
        if stale:
            f.write('## Stale triage entries\n\nNothing finds these any more; remove them from `audit_triage.txt`.\n\n')
            f.write(''.join('- `%s` (%s)\n' % (i, triage[i][1]) for i in stale) + '\n')
        if results:
            f.write('## Self-check\n\nThe code scan and the runs agree on %d of %d engine calls the runs reached.\n' % (
                agree, len(ran_ok | reached)))
            for t, l in (('The scan says stub, a run found code', wrong), ('A run hit a stub, the scan missed it', unseen)):
                if l:
                    f.write('\n%s: %s\n' % (t, ', '.join('`%s`' % n for n in l)))
    print('code: self-check %d agree, %d wrong, %d missed' % (agree, len(wrong), len(unseen)))
    print('%d confirmed, %d new, %d ignored, %d stale (%.0f s)\n%s' % (
        len(todo), len(new), len(ignored), len(stale), time.time() - t0, path))


if __name__ == '__main__':
    main()
