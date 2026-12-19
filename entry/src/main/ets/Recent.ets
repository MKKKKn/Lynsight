import { fileIo as fs } from '@kit.CoreFileKit'
import { common } from '@kit.AbilityKit'
import { Plan } from './Agent'
import { Turn } from './Conversation'
import { Draft, localDraft, isPickup, pickupCodes } from './Rules'

export class CalendarReceipt {
  key: string = ''
  origin: string = ''
  eventId: number = 0
}

export class Recent {
  receipts: CalendarReceipt[] = []
  text: string = ''
  time: number = 0
  plan?: Plan
  turns: Turn[] = []
}

export function recordTitle(row: Recent): string {
  const drafts = row.plan?.drafts ?? []
  const main = drafts[row.plan?.mainIndex ?? -1] ?? drafts.find((d: Draft) => !isPickup(d.title)) ?? drafts[0]
  if (main && main.title.trim()) return main.title.trim().slice(0,42)
  const text = row.text.trim()
  const local = localDraft(text,new Date(row.time))
  if (local.title && local.title !== text.slice(0,40)) {
    if (local.place && !local.title.includes(local.place)) return local.place + ' · ' + local.title
    return local.title
  }
  if (pickupCodes(text).length) return '取快递'
  const parts = text.split(/[。；！？\n]/).map((v: string) => v.trim()).filter((v: string) => v.length > 1)
  const key = parts.find((v: string) => /通知|报名|安排|截止|领取|缴费|预约|培训|提交|记得|参加|请于/.test(v))
  return (key || parts[0] || text).replace(/\s+/g,' ').slice(0,32)
}

// Accept the single-record format used by earlier builds.
export function loadHistory(ctx: common.Context): Recent[] {
  try {
    const raw = fs.readTextSync(ctx.filesDir + '/last-scan.json').trim()
    const rows = JSON.parse(raw.startsWith('[') ? raw : '[' + raw + ']') as Recent[]
    return rows.filter((r: Recent) => !!r && typeof r.text === 'string' && !!r.text.trim() &&
      Number.isFinite(r.time) && r.time > 0).slice(0,6)
  } catch { return [] }
}

function current(ctx: common.Context): Recent[] {
  return AppStorage.get<Recent[]>('scanHistory') ?? loadHistory(ctx)
}

export function readRecent(ctx: common.Context, id: number = 0): Recent {
  const rows = current(ctx)
  return (id ? rows.find((r: Recent) => r.time === id) : rows[0]) ?? new Recent()
}

function commit(ctx: common.Context, rows: Recent[]): void {
  const path = ctx.filesDir + '/last-scan.json'
  AppStorage.setOrCreate('scanHistory',rows)
  try {
    if (!rows.length) {
      if (fs.accessSync(path+'.tmp')) fs.unlinkSync(path+'.tmp')
      if (fs.accessSync(path)) fs.unlinkSync(path)
    } else {
      const file = fs.openSync(path+'.tmp',fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY)
      try { fs.writeSync(file.fd,JSON.stringify(rows)) } finally { fs.closeSync(file) }
      fs.renameSync(path+'.tmp',path)
    }
    AppStorage.setOrCreate('recentFailure',false)
  } catch { AppStorage.setOrCreate('recentFailure',true) }
}

export function writeRecent(ctx: common.Context, text: string, replaceId: number = 0): number {
  if (!text.trim()) return 0
  const rows = current(ctx)
  const data = new Recent()
  data.time = Math.max(Date.now(), (rows[0]?.time ?? 0)+1)
  data.text = text
  commit(ctx,[data,...rows.filter((r: Recent) => r.time !== replaceId)].slice(0,6))
  return data.time
}

export function updateRecord(ctx: common.Context, id: number, plan?: Plan, turns?: Turn[]): void {
  const rows = current(ctx)
  const index = rows.findIndex((r: Recent) => r.time === id)
  if (index < 0) return
  const next = rows.slice()
  const updated = new Recent()
  updated.time = id
  updated.text = rows[index].text
  updated.receipts = rows[index].receipts ?? []
  updated.plan = plan ?? rows[index].plan
  updated.turns = (turns ?? rows[index].turns ?? []).slice(-6)
  next[index] = updated
  commit(ctx,next)
}

export function deleteRecord(ctx: common.Context, id: number): void {
  commit(ctx,id ? current(ctx).filter((r: Recent) => r.time !== id) : [])
}

export function calendarKey(d: Draft): string {
  return JSON.stringify([d.title.trim(), d.date, d.clock, String(d.clock ? d.duration || 60 : 0),
    d.place.trim(), d.codes.join(',')])
}

export function originKey(d: Draft): string {
  return JSON.stringify([d.quote.trim(), d.codes.join(',')])
}

export function calendarStatus(records: Recent[], recordTime: number, d: Draft): string {
  const key = calendarKey(d)
  const origin = originKey(d)
  let changed = false
  for (const row of records) {
    for (const saved of row.receipts ?? []) {
      if (saved.key === key) return row.time === recordTime ? '已添加' : '可能重复'
      if (row.time === recordTime && saved.origin === origin) changed = true
    }
  }
  return changed ? '已修改' : ''
}

export function saveReceipt(ctx: common.Context, recordTime: number, d: Draft, eventId: number): void {
  if (!(eventId > 0)) return
  const rows = current(ctx)
  const index = rows.findIndex((r: Recent) => r.time === recordTime)
  if (index < 0) return
  const next = rows.slice()
  const row = JSON.parse(JSON.stringify(rows[index])) as Recent
  const receipt = new CalendarReceipt()
  receipt.key = calendarKey(d)
  receipt.origin = originKey(d)
  receipt.eventId = eventId
  row.receipts = [receipt,...(row.receipts ?? []).filter((r: CalendarReceipt) => r.key !== receipt.key)]
  next[index] = row
  commit(ctx,next)
}
