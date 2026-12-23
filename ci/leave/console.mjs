// 只在測試用的假 console：照 /api/copilot 的約定回答（示範資料），可以控制答多久、把連線切斷
import http from 'node:http'
import { randomUUID } from 'node:crypto'
const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
const threads = new Map(), msgs = new Map(), runs = new Map(), stops = new Set(), doing = new Set(), socks = new Set()
const cfg = { seconds: 12, route: 0, old: false, confirmMs: 3000 }
const log = { chat: 0, dup: 0, busy: 0, executed: 0, stopped: 0, finished: 0, drops: 0, hits: [] }
const LINES = ['昨天晨麥手作有 **9 筆訂單**，', '收款 NT$14,820，', '比前天多 2 筆。\n\n', '- 手工蛋捲禮盒 ×6\n', '- 海鹽奶油酥 ×4\n', '- 抹茶夾心 ×3\n\n', '還有 **2 筆還沒出貨**：', '林小姐的蛋捲禮盒、', 'Kevin 的公司禮品。', '都是今天下午要交給黑貓的。', '\n\n要不要我先把出貨單準備好？', '（答完了）']
const json = (rs, code, body) => { rs.writeHead(code, { 'content-type': 'application/json' }); rs.end(JSON.stringify(body)) }
const latest = () => [...threads.values()].at(-1) ?? null
async function answer(t, q, id, emit, gone) {
  const user = t.view.length; t.view.push({ kind: 'user', text: q })
  const push = (v) => { t.view.push(v); return v }
  const over = () => stops.has(id) || gone()
  const tool = push({ kind: 'tool', id: randomUUID(), name: 'list', label: '列出訂單（晨麥手作）', args: '{}', status: 'running' })
  emit({ type: 'tool', call: { ...tool, kind: undefined } })
  await sleep(700)
  Object.assign(tool, { status: 'ok', result: '…', ms: 700 }); emit({ type: 'tool-done', id: tool.id, status: 'ok', ms: 700 })
  if (q.includes('標成')) {
    const card = { id: randomUUID(), title: '把 #1042 標成已出貨', detail: '晨麥手作・林小姐・手工蛋捲禮盒 ×2', danger: false, typed: null, status: 'pending' }
    push({ kind: 'confirm', ...card }); emit({ type: 'confirm', card })
  } else {
    let a
    for (const l of LINES) {
      await sleep(cfg.seconds * 1000 / LINES.length)
      if (over()) { log.stopped++; break }
      if (!a) a = push({ kind: 'assistant', text: '' })
      a.text += l; emit({ type: 'text', text: l })
      if (l === LINES.at(-1)) log.finished++
    }
  }
  runs.delete(t.id); emit({ type: 'done' })
}
http.createServer(async (rq, rs) => {
  const url = new URL(rq.url, 'http://x'); let raw = ''; for await (const c of rq) raw += c
  const body = raw ? JSON.parse(raw) : {}; const p = url.pathname
  log.hits.push(`${rq.method} ${p}${url.search}`)
  if (p === '/ctl') { Object.assign(cfg, body.cfg ?? {}); if (body.drop) { for (const s of socks) s.destroy(); log.drops++ } if (body.reset) { threads.clear(); msgs.clear(); for (const k in log) log[k] = k === 'hits' ? [] : 0 } return json(rs, 200, { log, view: latest()?.view }) }
  if (p === '/api/copilot/chat') {
    const id = body.messageId ?? randomUUID()
    if (!cfg.old && msgs.has(id)) { log.dup++; return json(rs, 409, { error: '這一句已經送到了', code: 'duplicate', threadId: msgs.get(id) }) }
    if (!cfg.old && runs.has(body.threadId)) { log.busy++; return json(rs, 409, { error: 'Xena 還在回答上一句', code: 'running' }) }
    log.chat++
    let closed = false; rs.on('close', () => { closed = true; socks.delete(rq.socket) }); socks.add(rq.socket)
    let t = threads.get(body.threadId); if (!t) { t = { id: randomUUID(), title: body.message.slice(0, 40), view: [] }; threads.set(t.id, t) }
    msgs.set(id, ''); if (cfg.route) await sleep(cfg.route)
    msgs.set(id, t.id); runs.set(t.id, id)
    rs.writeHead(200, { 'content-type': 'text/event-stream; charset=utf-8' }); rs.write(': stream\n\n')
    const emit = (e) => { if (!closed) rs.write(`data: ${JSON.stringify(e)}\n\n`) }
    emit({ type: 'thread', id: t.id, title: t.title })
    await answer(t, body.message, id, emit, () => cfg.old && closed); if (!closed) rs.end(); return
  }
  if (p === '/api/copilot/stop') { if (cfg.old) return json(rs, 404, { error: 'x' }); stops.add(body.messageId); return json(rs, 200, { ok: true }) }
  if (p === '/api/copilot/confirm') {
    const card = [...threads.values()].flatMap((t) => t.view).find((v) => v.kind === 'confirm' && v.id === body.id)
    if (doing.has(body.id)) return json(rs, 409, { error: '這個確認正在執行，等一下就好', code: 'busy' })
    socks.add(rq.socket); rs.on('close', () => socks.delete(rq.socket))
    if (card.status === 'pending') { doing.add(body.id); log.executed++; await sleep(cfg.confirmMs); Object.assign(card, { status: body.decision === 'approve' ? 'done' : 'cancelled', result: '已標成已出貨' }); doing.delete(body.id) }
    const { kind, ...c } = card; return json(rs, 200, { card: c })
  }
  if (p === '/api/copilot/threads') return json(rs, 200, { threads: [...threads.values()].map((t) => ({ id: t.id, title: t.title })) })
  if (p === '/api/copilot') {
    const m = cfg.old ? null : url.searchParams.get('message'), th = url.searchParams.get('thread')
    const t = m ? threads.get(msgs.get(m)) ?? null : th ? threads.get(th) ?? null : latest()
    return json(rs, 200, { problem: null, quota: null, auto: true, thread: t, ...(cfg.old ? {} : { running: (m && msgs.get(m) === '') || (!!t && runs.has(t.id)), runError: null }) })
  }
  json(rs, 404, { error: 'not found' })
}).listen(8787, '127.0.0.1', () => console.log('假 console 開好了'))
