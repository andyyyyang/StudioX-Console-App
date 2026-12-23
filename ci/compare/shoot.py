import json, os, re, subprocess, sys, time
v, app = sys.argv[1], sys.argv[2]
os.makedirs('/tmp/out', exist_ok=True)
def sh(*a, t=120):
    try: return subprocess.run(a, capture_output=True, text=True, timeout=t).stdout
    except subprocess.TimeoutExpired: print('逾時', a); return ''
def net(m): open('/tmp/studiox-net.txt', 'w').write(m)
d = json.loads(sh('xcrun', 'simctl', 'list', 'devices', 'available', '-j'))['devices']
ks = sorted([k for k in d if 'iOS' in k], key=lambda k: [int(x) for x in re.findall(r'\d+', k)])
dev = next(x['udid'] for n in ('iPhone 17 Pro', 'iPhone 16 Pro') for k in reversed(ks) for x in d[k] if x['name'] == n)
S = lambda *a, t=120: sh('xcrun', 'simctl', *a, t=t)
S('boot', dev); S('bootstatus', dev, '-b', t=300)
S('status_bar', dev, 'override', '--time', '9:41', '--batteryState', 'charged', '--batteryLevel', '100', '--wifiBars', '3', '--cellularBars', '4')
S('install', dev, app, t=180)
B = 'tw.studiox.console'
lang = ['-demo', '-AppleLanguages', '(zh-Hant)', '-AppleLocale', 'zh_TW']
def go(name, args, wait, off=None, cold=False, look=''):
    S('terminate', dev, B)
    net('off' if cold else 'on')
    S('launch', dev, B, *lang, *args)
    time.sleep(wait)
    if off: net('off'); time.sleep(off)
    p = f'/tmp/{name}.png'
    S('io', dev, 'screenshot', p)
    subprocess.run(['sips', '-Z', '1500', '-s', 'format', 'jpeg', '-s', 'formatOptions', '88', p, '--out', f'/tmp/out/{name}-{look}.jpg'], capture_output=True)
    print(name, look, time.strftime('%T'), flush=True)
S('launch', dev, B, *lang); time.sleep(20)
says = '有幾筆等出貨？|把林小涵那張標成已出貨'
for look in sys.argv[3:] or ('light', 'dark'):
    S('ui', dev, 'appearance', look)
    go('home', [], 13, look=look)
    go('inbox', ['-demoTab', 'inbox'], 8, look=look)
    go('site', ['-demoRoute', 'site'], 9, look=look)
    go('orders', ['-demoTab', 'orders'], 8, look=look)
    go('order', ['-demoRoute', 'order'], 8, look=look)
    go('off-home', ['-tdRefreshOff', 'YES'], 12, off=6, look=look)
    go('off-chat', ['-demoTab', 'orders', '-tdSay', says], 9, off=8, look=look)
    go('off-cold', [], 8, cold=True, look=look)
