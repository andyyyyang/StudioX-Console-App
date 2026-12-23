import json, os, re, subprocess, sys, time, urllib.request
group, app = sys.argv[1], sys.argv[2]
OUT = '/tmp/out'; os.makedirs(OUT, exist_ok=True); results = []
def sh(*a, t=120):
    try: return subprocess.run(a, capture_output=True, text=True, timeout=t).stdout
    except subprocess.TimeoutExpired: print('逾時', a, flush=True); return ''
S = lambda *a, t=120: sh('xcrun', 'simctl', *a, t=t)
d = json.loads(S('list', 'devices', 'available', '-j'))['devices']
ks = sorted([k for k in d if 'iOS' in k], key=lambda k: [int(x) for x in re.findall(r'\d+', k)])
dev = next(x['udid'] for n in ('iPhone 17 Pro', 'iPhone 16 Pro') for k in reversed(ks) for x in d[k] if x['name'] == n)
B = 'tw.studiox.console'
S('boot', dev); S('bootstatus', dev, '-b', t=300)
S('status_bar', dev, 'override', '--time', '9:41', '--batteryState', 'charged', '--batteryLevel', '100', '--wifiBars', '3', '--cellularBars', '4')
S('install', dev, app, t=180)
def ctl(**k):
    r = urllib.request.Request('http://127.0.0.1:8787/ctl', data=json.dumps(k).encode(), headers={'content-type': 'application/json'})
    return json.loads(urllib.request.urlopen(r, timeout=10).read())
n = [0]
def cmd(c, arg=''):
    n[0] += 1; open('/tmp/sx-cmd.tmp', 'w').write(f'{n[0]}-{time.time()}\t{c}\t{arg}'); os.replace('/tmp/sx-cmd.tmp', '/tmp/sx-cmd.txt')
def st(fresh=True, wait=25):
    end = time.time() + wait
    while time.time() < end:
        try:
            s = json.load(open('/tmp/sx-state.json'))
            if not fresh or time.time() - s['at'] < 1.5: return s
        except Exception: pass
        time.sleep(.2)
    return {'items': [], 'busy': None, 'voice': '?', 'lines': [], 'pid': 0, 'at': 0, 'reply': ''}
def until(f, wait=30):
    end = time.time() + wait; s = {}
    while time.time() < end:
        s = st()
        if f(s): return s
        time.sleep(.3)
    return s
def launch(kill=False):
    if kill: S('terminate', dev, B)
    S('launch', dev, B, '-demo', '-fakeConsole', '-AppleLanguages', '(zh-Hant)', '-AppleLocale', 'zh_TW')
def fresh(**cfg):
    ctl(reset=True, cfg={'seconds': 12, 'route': 0, 'old': False, 'confirmMs': 3000, **cfg})
    S('terminate', dev, B); S('spawn', dev, 'defaults', 'delete', B, 'xena.run')
    launch(); until(lambda s: s['at'] and time.time() - s['at'] < 1.5, 40); time.sleep(4)
def away():
    S('launch', dev, 'com.apple.Preferences'); end = time.time() + 20
    while time.time() < end and st(fresh=False).get('app') != 2: time.sleep(.2)
def back(): launch()
def why():
    o = S('spawn', dev, 'log', 'show', '--last', '4m', '--style', 'compact', '--predicate', 'eventMessage CONTAINS "tw.studiox.console" AND (eventMessage CONTAINS[c] "terminat" OR eventMessage CONTAINS[c] "jetsam" OR eventMessage CONTAINS[c] "expir" OR eventMessage CONTAINS[c] "exited")', t=60)
    return [l[:400] for l in o.splitlines()][-14:]
said = lambda s: ''.join(i['t'] for i in s['items'] if i['k'] == 'assistant')
notes = lambda s: [i['t'] for i in s['items'] if i['k'] == 'notice']
users = lambda s: sum(i['k'] == 'user' for i in s['items'])
def shot(name):
    p = f'/tmp/{name}.png'; S('io', dev, 'screenshot', p)
    subprocess.run(['sips', '-Z', '1500', '-s', 'format', 'jpeg', '-s', 'formatOptions', '85', p, '--out', f'{OUT}/{name}.jpg'], capture_output=True)
def ok(name, cond, s, extra=None):
    r = {'name': name, 'ok': bool(cond), 'said': said(s)[-60:], 'notes': notes(s), 'users': users(s), 'log': {k: v for k, v in ctl()['log'].items() if k != 'hits'}, 'extra': extra}
    if not cond: r['state'] = s; r['hits'] = ctl()['log']['hits'][-25:]
    results.append(r); print(('✓' if cond else '✗'), name, json.dumps(r, ensure_ascii=False), flush=True)
    json.dump(results, open(f'{OUT}/results-{group}.json', 'w'), ensure_ascii=False, indent=1)
Q = '昨天賣了多少？'; END = '準備好？'
done = lambda s: not s['busy'] and END in said(s)
one = lambda s: users(s) == 1 and ctl()['log']['chat'] == 1 and not notes(s)

def short():
    fresh(); cmd('ask', Q); until(lambda s: len(said(s)) > 10); pid = st()['pid']; shot('short-1-asking')
    away(); time.sleep(5); back(); time.sleep(1); shot('short-2-back'); s = until(done); shot('short-3-done')
    ok('切出去 5 秒', done(s) and one(s) and s['pid'] == pid, s)
def dropped():
    fresh(seconds=20); cmd('ask', Q); until(lambda s: len(said(s)) > 10); away(); time.sleep(3); ctl(drop=True); time.sleep(4); back(); s = until(done, 40)
    ok('切出去時網路斷掉', done(s) and one(s), s)
def long():
    fresh(seconds=130); cmd('ask', Q); until(lambda s: len(said(s)) > 10); pid = st()['pid']; before = said(st())
    away(); time.sleep(48); last = st(fresh=False)['at']; paused = time.time() - last; ctl(drop=True)
    back(); s = until(lambda s: s['pid'] and time.time() - s['at'] < 1.5, 20); gone = s['pid'] != pid
    if gone: print('App 在背景被系統收掉了', json.dumps(why(), ensure_ascii=False), flush=True); time.sleep(3); cmd('open')
    s = until(lambda s: len(said(s)) > len(before) + 5, 12); mid = said(s); shot('long-1-back'); running = s['busy']; s = until(done, 120); shot('long-2-done')
    ok('切出去 48 秒，回來還在答', done(s) and one(s) and running and len(mid) > len(before), s, {'被 iOS 暫停了幾秒': round(paused, 1), '被系統收掉': gone})
def early():
    fresh(); cmd('ask', Q); s = until(done); ctl(cfg={'route': 6000}); cmd('ask', '那前天呢？'); time.sleep(2); away(); time.sleep(1); ctl(drop=True); time.sleep(1); back(); time.sleep(1.5); mid = st(); s = until(lambda s: done(s) and said(s).count(END) == 2, 40)
    ok('第二句剛送出就離開、斷線：不拿上一個回答充當', mid['busy'] and said(s).count(END) == 2 and users(s) == 2 and not notes(s), s)
def longdone():
    fresh(seconds=25); cmd('ask', Q); until(lambda s: len(said(s)) > 5); away(); time.sleep(5); ctl(drop=True); time.sleep(45); back(); t0 = time.time(); s = until(done, 20)
    ok('切出去 50 秒，回來已經答完', done(s) and one(s), s, {'回來幾秒看到': round(time.time() - t0, 1)})
def killed():
    fresh(seconds=100); cmd('ask', Q); until(lambda s: len(said(s)) > 10); pid = st()['pid']; away(); time.sleep(3); S('terminate', dev, B); time.sleep(8)
    launch(); until(lambda s: s['pid'] != pid, 30); time.sleep(3); cmd('open'); s = until(lambda s: len(said(s)) > 10, 15); running = s['busy']; time.sleep(1); shot('killed-1-reopen'); s = until(done, 100); shot('killed-2-done')
    ok('App 被關掉，重開還在答', done(s) and one(s) and s['pid'] != pid and running, s)
def killeddone():
    fresh(seconds=10); cmd('ask', Q); until(lambda s: len(said(s)) > 3); pid = st()['pid']; S('terminate', dev, B); time.sleep(14)
    launch(); until(lambda s: s['pid'] != pid, 30); time.sleep(3); cmd('open'); s = until(done, 20)
    ok('App 被關掉，重開已經答完', done(s) and one(s), s)
def confirm():
    fresh(confirmMs=5000); cmd('ask', '把 #1042 標成已出貨'); s = until(lambda s: any(i['k'] == 'confirm' for i in s['items']) and not s['busy']); time.sleep(1); shot('confirm-1')
    ex0 = ctl()['log']['executed']; cmd('confirm'); time.sleep(1.5); away(); time.sleep(1); ctl(drop=True); time.sleep(6); back()
    s = until(lambda s: any(i['k'] == 'confirm' and i['t'] == 'done' for i in s['items']), 25); time.sleep(1); shot('confirm-2'); log = ctl()['log']
    ok('按了確認就離開、斷線：只做一次，回來看得到結果', ex0 == 0 and log['executed'] == 1 and any(i['k'] == 'confirm' and i['t'] == 'done' for i in s['items']), s, {'送出確認幾次': sum('confirm' in h for h in log['hits'])})
def stop():
    fresh(seconds=20); cmd('ask', Q); until(lambda s: len(said(s)) > 10); cmd('stop'); time.sleep(3); s = st(); log = ctl()['log']
    first = log['stopped'] == 1 and not s['busy']; cmd('ask', '那前天呢？'); s = until(done, 40)
    ok('按停止真的停，馬上再問也可以', first and done(s) and users(s) == 2, s)
def offline():
    fresh(); [os.kill(int(p), 9) for p in sh('lsof', '-ti', 'tcp:8787', '-sTCP:LISTEN').split()]; time.sleep(1); cmd('ask', Q); time.sleep(5); s = st(); shot('offline'); 
    subprocess.Popen(['node', 'ci/leave/console.mjs'], stdout=open('/tmp/console.log', 'a'), stderr=subprocess.STDOUT)
    for _ in range(40):
        try: ctl(); break
        except Exception: time.sleep(1)
    ok('沒網路時問：一句話說清楚，不會之後自己送出', not s['busy'] and len(notes(s)) == 1 and '沒有網路' in notes(s)[0] and ctl()['log']['chat'] == 0, s)
def old():
    fresh(seconds=20, old=True); cmd('ask', Q); until(lambda s: len(said(s)) > 10); away(); time.sleep(3); ctl(drop=True); time.sleep(3); back(); s = until(lambda s: not s['busy'], 20); time.sleep(1); s = st()
    ok('雲端還是舊版時斷線：說清楚，不亂跳', not s['busy'] and len(notes(s)) == 1 and '沒有答完' in notes(s)[0], s)
def voice():
    fresh(seconds=70); cmd('voice'); time.sleep(3); cmd('say', Q); until(lambda s: len(said(s)) > 5); s0 = st(); shot('voice-0-before'); away(); time.sleep(3); a = st(fresh=False); ctl(drop=True); time.sleep(40)
    paused = time.time() - st(fresh=False)['at']; back(); s1 = until(lambda s: s.get('app') == 0 and s['voice'] in ('thinking', 'speaking'), 15); time.sleep(1); shot('voice-1-back'); s = until(done, 60); s = until(lambda s: s['voice'] == 'listening', 40); shot('voice-2-done')
    ok('用說的問到一半離開 45 秒：畫面還在，回來接著說', done(s) and one(s) and a['voice'] == 'paused' and s1['voice'] in ('thinking', 'speaking') and len(s['lines']) > len(a['lines']), s, {'離開前': s0['voice'], '離開時': a['voice'], '剛回來': s1['voice'], '最後': s['voice'], '被 iOS 暫停了幾秒': round(paused), '離開前說的': a['lines'], '全部說的': s['lines']})
def looks():
    B2 = ['-demo', '-AppleLanguages', '(zh-Hant)', '-AppleLocale', 'zh_TW']
    for look in ('light', 'dark'):
        S('ui', dev, 'appearance', look)
        for name, args, wait in (('home', [], 13), ('inbox', ['-demoTab', 'inbox'], 8), ('site', ['-demoRoute', 'site'], 9), ('off-home', ['-tdRefreshOff', 'YES'], 11)):
            S('terminate', dev, B); open('/tmp/sx-net.txt', 'w').write('on'); S('launch', dev, B, *B2, *args); time.sleep(wait)
            if name == 'off-home': open('/tmp/sx-net.txt', 'w').write('off'); time.sleep(5)
            shot(f'{name}-{look}')
    open('/tmp/sx-net.txt', 'w').write('on')
ALL = [long, longdone, short, dropped, stop, old]
G = {'h1': ALL + [offline], 'h2': ALL + [offline], 'h3': [killed, offline] + ALL, 'g1': ALL, 'g2': ALL, 'g3': ALL, 'f5': [long, longdone, long], 'f3': [long, short, stop], 'f4': [dropped, longdone, old], 'f': [short, dropped, long, stop, longdone, old], 'f2': [long, short, dropped, stop, old, longdone], 'e': [looks, voice, early], 'd': [looks], 'a': [short, dropped, long, stop], 'b': [killed, killeddone, confirm, offline], 'c': [longdone, voice, old, early]}
for f in G[group]:
    try: f()
    except Exception as e: results.append({'name': f.__name__, 'ok': False, 'error': repr(e)}); print('✗', f.__name__, repr(e), flush=True); json.dump(results, open(f'{OUT}/results-{group}.json', 'w'), ensure_ascii=False, indent=1)
sys.exit(0 if all(r['ok'] for r in results) else 1)
