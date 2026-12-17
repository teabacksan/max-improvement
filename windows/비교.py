# 세 PC(집·사무실·방송실)의 PC상태 zip을 나란히 비교 (2026-12-17 현안)
# 사용: python -I 비교.py <zip 또는 폴더>...  → 같은 폴더에 비교표.md
import json, sys, zipfile
from pathlib import Path

def load(p):
    with zipfile.ZipFile(p) as z:
        name = next(n for n in z.namelist() if n.replace(chr(92), '/').endswith('summary.json'))
        return json.loads(z.read(name).decode('utf-8-sig'))

def as_list(x):
    return x if isinstance(x, list) else ([x] if x else [])

paths = []
for a in sys.argv[1:]:
    p = Path(a)
    paths += sorted(p.glob('PC상태_*.zip')) if p.is_dir() else [p]
if not paths:
    sys.exit('zip 파일을 주세요')
rows = [load(p) for p in paths]
latest = {}
for r in rows:  # PC마다 가장 최근 것만
    if r['pc'] not in latest or r['collectedAt'] > latest[r['pc']]['collectedAt']:
        latest[r['pc']] = r
pcs = list(latest.values())

def ram(r):
    m = as_list(r['ram'].get('modules'))
    mods = ', '.join(f"{x.get('GB')}GB {x.get('ConfiguredClockSpeed')}MHz {(x.get('PartNumber') or '').strip()}" for x in m)
    return f"{r['ram']['totalGB']}GB (사용 가능 {r['ram']['availableGB']}GB) / {len(m)}개: {mods}"

def pagefile(r):
    pf = as_list(r.get('pagefile'))
    return ', '.join(f"{x['AllocatedBaseSize']}MB(최고 {x['PeakUsage']}MB)" for x in pf) or '없음'

def gpus(r):
    return '<br>'.join(f"{g['Name']} {g['DriverVersion']} ({g.get('DriverDate')})" for g in as_list(r.get('gpu')))

def disks(r):
    return '<br>'.join(f"{d['FriendlyName']} {d['MediaType']} {d['HealthStatus']}" for d in as_list(r.get('disks')))

def crashes(r):
    a = r.get('appCrashes') or {}
    top = ', '.join(f"{x['app']} {x['count']}" for x in as_list(a.get('apps'))[:5])
    return f"{a.get('total', 0)}번 / 프로그램 {len(as_list(a.get('apps')))}개 / 응답 없음 {a.get('hangs', 0)}<br>{top}"

def film(r):
    c = as_list(r.get('watchedCrashes'))
    return '<br>'.join(f"{x['Time'][:16]} {x.get('App','')} {x['Exception']} {x['Offset']} {x['Module']}" for x in c) or '없음'

items = [('상태', lambda r: r.get('light', '-')), ('모은 시각', lambda r: r['collectedAt'].replace('T', ' ')[:16]), ('관리자', lambda r: '예' if r['admin'] else '아니오'),
         ('Windows', lambda r: f"{r['os']['caption']} {r['os']['build']}, 켜진 지 {r['os']['uptimeHours']}시간"),
         ('CPU', lambda r: r['cpu']), ('메인보드·BIOS', lambda r: f"{r['board']} / {r['bios']}"), ('램', ram), ('페이지 파일', pagefile),
         ('커밋/한도', lambda r: f"{r['ram'].get('commitGB')} / {r['ram'].get('commitLimitGB')}GB"), ('그래픽', gpus), ('디스크', disks)]
events = list((pcs[0].get('systemEvents') or {}).keys())
items += [(e, (lambda k: lambda r: str((r.get('systemEvents') or {}).get(k, '-')))(e)) for e in events]
items += [('프로그램 꺼짐(전체)', crashes), ('지켜볼 프로그램 꺼짐', film), ('지켜볼 프로그램 자체 꺼짐 기록', lambda r: ', '.join(as_list(r.get('watchedCrashFiles'))) or '없음'),
          ('의심 신호', lambda r: '<br>'.join(as_list(r.get('signals'))) or '없음')]

out = ['# PC 상태 비교표', '', '| 항목 | ' + ' | '.join(r['pc'] for r in pcs) + ' |', '|---|' + '---|' * len(pcs)]
for label, f in items:
    vals = []
    for r in pcs:
        try: vals.append(str(f(r)).replace('|', '/'))
        except Exception as ex: vals.append(f'(읽기 실패: {ex})')
    out.append(f'| {label} | ' + ' | '.join(vals) + ' |')
target = (Path(sys.argv[1]) if Path(sys.argv[1]).is_dir() else Path(sys.argv[1]).parent) / '비교표.md'
target.write_text('\n'.join(out) + '\n', encoding='utf-8')
print(target)
