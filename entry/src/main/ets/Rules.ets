export class Suggestion {
  label: string = ''
  kind: string
  value: string
  time: number
  constructor(kind: string, value: string, time: number = 0) {
    this.kind = kind
    this.value = value
    this.time = time
  }
}

function two(n: number): string {
  return n.toString().padStart(2, '0')
}

function chineseNumber(raw: string): string {
  const digits = '零一二三四五六七八九'
  const value = raw.replace(/两/g,'二')
  const tens = value.indexOf('十')
  if (tens < 0) return String(digits.indexOf(value))
  const high = tens === 0 ? 1 : digits.indexOf(value[0])
  const low = tens === value.length-1 ? 0 : digits.indexOf(value[tens+1])
  return String(high * 10 + low)
}

export function eventTitle(source: string): string {
  const match = source.replace(/\s/g,'').match(/打篮球|打羽毛球|打乒乓球|打网球|踢足球|跑步|游泳|聚餐|班会|答辩|考试|面试|会议|讲座|上课|实验课|开会|提交作业/)
  return match ? match[0] : '灵识日程'
}

function eventTime(input: string, now: Date): Suggestion | undefined {
  const s = input.replace(/\s/g, '')
    .replace(/[一二两三四五六七八九]?十[一二三四五六七八九]?|[一二两三四五六七八九]/g,
      (num: string, pos: number, whole: string) => {
        const tail = whole.slice(pos + num.length)
        if (/(周|星期)$/.test(whole.slice(0,pos))) return num
        return /^(天后|点|分)/.test(tail) ? chineseNumber(num) : num
      })
  const dates = s.match(/今天|明天|后天|大后天|\d+天后|(?:本|这|下)?(?:周|星期)[一二三四五六日天]|(?:\d{4}年)?\d{1,2}月\d{1,2}日|\d{4}-\d{1,2}-\d{1,2}/g)
  
  const clocks = s.match(/(?:上午|下午|晚上|中午|早上|凌晨)?\d{1,2}(?:[:：]\d{2}|点(?:半|\d{1,2}分?)?)/g)
  if (!dates && !clocks) return undefined
  if ((dates && dates.length !== 1) || (clocks && clocks.length !== 1)) {
    return new Suggestion('待核对', '请只选择一个日期和一个具体时间')
  }
  const d = new Date(now.getTime())
  if (dates) {
    const day = dates[0]
    const offset = day.endsWith('天后') ? Number(day.slice(0,-2)) : ['今天','明天','后天','大后天'].indexOf(day)
    if (offset > 365) return new Suggestion('待核对','请核对相对日期')
    if (offset >= 0) d.setDate(d.getDate()+offset)
    else if (/周|星期/.test(day)) {
      const weekday = '一二三四五六日'.indexOf(day.slice(-1).replace('天','日'))
      let diff = weekday - (d.getDay()+6)%7
      if (day.startsWith('下')) diff += 7
      d.setDate(d.getDate()+diff)
    } else {
      const parts = day.match(/\d+/g)
      if (!parts) return undefined
      const year = parts.length === 3 ? Number(parts[0]) : now.getFullYear()
      const month = Number(parts[parts.length-2])
      const date = Number(parts[parts.length-1])
      d.setFullYear(year,month-1,date)
      if (d.getMonth() !== month-1 || d.getDate() !== date) return new Suggestion('待核对','日期无效，请检查原文')
    }
  }
  if (!clocks) return new Suggestion('日程', dateText(d))
  const clock = clocks[0]
  const nums = clock.match(/\d+/g)
  if (!nums) return undefined
  let hour = Number(nums[0])
  const minute = clock.includes('半') ? 30 : Number(nums[1] || 0)
  if (/下午|晚上/.test(clock) && hour < 12) hour += 12
  if (clock.includes('中午') && hour < 6) hour += 12
  if (/凌晨|上午/.test(clock) && hour === 12) hour = 0
  if (hour > 23 || minute > 59) return new Suggestion('待核对','时间无效，请检查原文')
  d.setHours(hour,minute,0,0)
  if (!dates) return new Suggestion('日程',two(hour)+':'+two(minute))
  const stamp = d.getFullYear()+'-'+two(d.getMonth()+1)+'-'+two(d.getDate())+' '+two(hour)+':'+two(minute)
  return new Suggestion('日程',stamp,d.getTime())
}

export function suggestions(input: string, now: Date = new Date()): Suggestion[] {
  const items: Suggestion[] = []
  const text = input.replace(/[０-９]/g, (c: string) => String.fromCharCode(c.charCodeAt(0)-65248))
  const urls = text.match(/https?:\/\/[a-z0-9.-]+\.[a-z]{2,}(?:[/?#][^\s，。！？；、“”<>]*)?/gi) || []
  let rest = text
  for (const raw of urls) {
    const url = raw.replace(/[.,;!）)]+$/, '')
    rest = rest.replace(raw, ' ')
    if (!items.some((a: Suggestion) => a.value === url)) items.push(new Suggestion('网址',url))
  }
  for (const code of pickupCodes(rest)) items.push(new Suggestion('取件码',code))
  const emails = rest.match(/[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}/gi) || []
  for (const email of emails) {
    rest = rest.replace(email,' ')
    if (!items.some((a: Suggestion) => a.value === email)) items.push(new Suggestion('邮箱',email))
  }
  const phones = rest.match(/(?:\+86[\s-]*)?\b1[\s－-]*[3-9](?:[\s－-]*\d){9}\b/g) || []
  for (const raw of phones) {
    const phone = raw.replace(/[\s－-]/g,'').replace(/^\+86/,'')
    if (!items.some((a: Suggestion) => a.value === phone)) items.push(new Suggestion('手机号',phone))
  }
  annotateItems(rest,items)
  const event = eventTime(rest,now)
  if (event) items.push(event)
  return items
}
// Two-part codes need an explicit pickup label: a bare range may be a date or a room.
export function pickupCodes(input: string): string[] {
  const text = input.replace(/[０-９]/g, (c: string) => String.fromCharCode(c.charCodeAt(0)-65248))
    .replace(/https?:\/\/\S+/gi,' ')
  const matches = text.match(/(?:取\s*[件货包]|提\s*货)\s*码[\s：:为是]*(?:\d{1,3}[ \t]*[-－—–一][ \t]*\d{1,3}[ \t]*[-－—–一][ \t]*\d{3,6}|\d{1,3}[ \t]*[-－—–一][ \t]*\d{2,6}|\d{4,8})(?!\d|[ \t]*[-－—–一][ \t]*\d)|\b\d{1,3} *[-－—–一] *\d{1,3} *[-－—–一] *\d{4,6}\b/g) || []
  const codes: string[] = []
  for (const raw of matches) {
    const code = raw.replace(/[^0-9－—–一-]/g,'').replace(/[－—–一]/g,'-')
    if (!codes.includes(code)) codes.push(code)
  }
  return codes
}

export function eventNotes(input: string): string {
  return input.split(/[-。；;]?\n|[。；;]/).filter((line: string) =>
    !/取件码|取货码|提货码|验证码|\b\d{1,3} *[-－—一] *\d{1,3} *[-－—一] *\d{4,6}\b/.test(line)
  ).join('\n').trim()
}


export function dateText(d: Date): string {
  return d.getFullYear()+'-'+two(d.getMonth()+1)+'-'+two(d.getDate())
}

export function timestamp(day: string, clock: string): number {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(day) || !/^([01]\d|2[0-3]):[0-5]\d$/.test(clock)) return NaN
  const parts = day.split('-').map((v: string) => Number(v))
  const d = new Date(parts[0], parts[1]-1, parts[2], Number(clock.slice(0,2)), Number(clock.slice(3)))
  if (dateText(d) !== day || two(d.getHours())+':'+two(d.getMinutes()) !== clock) return NaN
  return d.getTime()
}

export class Draft {
  edited: boolean = false
  title: string = ''
  date: string = ''
  clock: string = ''
  period: string = ''
  place: string = ''
  quote: string = ''
  warning: string = ''
  ai: boolean = false
  codes: string[] = []
  details: string[] = []
}

export function localDraft(part: string, now: Date = new Date()): Draft {
  const draft = new Draft()
  draft.quote = part
  const compact = part.replace(/\s/g,'')
  const activity = compact.match(/约会|喝咖啡|散步|走走|闲逛|骑行|看电影|爬山|看展|复习|还书|逛街|游泳|跑步/)
  const destination = compact.match(/(?:去|前往|到)([\u4e00-\u9fa5]{0,10}?(?:湖|公园|购物中心|商场|城|广场|图书馆|博物馆|体育馆|球场|海边|河边))/)
  const title = activity ? (destination ? destination[1] : '') + activity[0] : eventTitle(part)
  draft.title = title === '灵识日程' ? part.trim().slice(0,40) : title
  const place = part.match(/(?:教学楼|实验楼|图书馆|教室)\s*[A-Za-z]?\d{1,4}/)
  if (isPickup(title) || (title === '灵识日程' && /[拿取领]快递/.test(compact) && !/走走|闲逛/.test(compact))) {
    draft.title = '取快递'
    draft.codes = pickupCodes(part)
    draft.details = pickupDetails(suggestions(part),draft.codes)
  }
  draft.place = place ? place[0] : destination ? destination[1] : ''
  const period = part.match(/早上|上午|中午|下午|晚上|凌晨/)
  draft.period = period ? period[0] : ''
  const item = suggestions(part,now).find((s: Suggestion) => s.kind === '日程' || s.kind === '待核对')
  if (item && item.kind === '日程') {
    draft.date = item.value.includes('-') ? item.value.slice(0,10) : ''
    draft.clock = item.value.includes(':') ? item.value.slice(-5) : ''
  } else if (item) draft.warning = item.value
  return draft
}

export function schedules(text: string, now: Date = new Date()): Draft[] {
  const whole = localDraft(text,now)
  if (/取消|改到|改为|推迟|调整至/.test(text)) return []
  const split = text.split(/[，,。；;\n]/).map((part: string) => localDraft(part,now))
    .filter((d: Draft) => !!d.date || !!d.clock)
  if (split.length > 1 && split.every((d: Draft) => !!d.date)) return split
  if (whole.warning || whole.date || whole.clock || whole.period || /周末|记得|有空/.test(text)) return [whole]
  return []
}


export function isPickup(title: string): boolean {
  return /(?:取|拿|领|收).{0,4}(快递|包裹)|取件|取货|提货/.test(title)
}

export function calendarNotes(draft: Draft): string {
  const notes = eventNotes(draft.quote)
  const lines: string[] = []
  if (draft.codes.length) lines.push('取件码：' + draft.codes.join('、'))
  for (const detail of draft.details) {
    if (!notes.replace(/\s/g,'').includes(detail.replace(/\s/g,''))) lines.push(detail)
  }
  if (notes) lines.push(draft.edited ? '修改前的识别原文：' + notes : notes)
  return lines.join('\n')
}

function annotateItems(text: string, items: Suggestion[]): void {
  const compact = text.replace(/\s/g,'').replace(/[－—–]/g,'-')
  for (const item of items) {
    if (item.kind === '手机号') {
      const digits = compact.replace(/(\d)-(?=\d)/g,'$1')
      const pos = digits.indexOf(item.value)
      if (pos < 0) continue
      const before = digits.slice(0,pos).replace(/(?:\+86)?$/,'')
      const owner = before.match(/(?:^|[，,。；;！、：:】]|联系人|请联系|联系|致电)([\u4e00-\u9fffA-Za-z]{1,20}?)的?(?:联系电话|电话号码|手机号码|手机号|电话|手机|热线|联系方式)(?:是|为)?[：:]?$/)
      const named = before.match(/(?:联系人[：:]?|请联系|联系|致电)([\u4e00-\u9fffA-Za-z]{2,10})[：:]?$/)
      const after = digits.slice(pos+item.value.length).match(/^[（(]([\u4e00-\u9fffA-Za-z]{2,12})[）)]/)
      const name = owner ? owner[1] : named ? named[1] : after ? after[1] : ''
      if (!/^(?:联系|联系电话|电话|手机|请|拨打|请拨打|号码|我的|是)$/.test(name)) item.label = name
    } else if (item.kind === '取件码') {
      const regions = compact.split(/[。；;！？]/).filter((part: string) => pickupCodes(part).includes(item.value))
      if (regions.length !== 1) continue
      const names: string[] = []
      for (const clause of regions[0].split(/[，,：:【】]/)) {
        const place = clause.split(/(?:已送达|已到达|已放至|已存放在|已到|已放在|前往|送至|去|在|到)/).pop() || ''
        const station = place.match(/^([\u4e00-\u9fffA-Za-z0-9·-]{1,25}驿站(?:[（(][^()（）]{1,24}[）)]|[\u4e00-\u9fffA-Za-z0-9·-]{1,18}店)?)/)
        if (station && !names.includes(station[1])) names.push(station[1])
      }
      if (names.length === 1) item.label = names[0]
    }
  }
}

export function pickupDetails(items: Suggestion[], codes: string[]): string[] {
  const lines: string[] = []
  for (const item of items) {
    if (!item.label) continue
    if (item.kind === '取件码' && codes.includes(item.value)) {
      const line = (codes.length > 1 ? item.value + ' · ' : '') + '取件地点：' + item.label
      if (!lines.includes(line)) lines.push(line)
    }
    if (item.kind === '手机号' && /驿站|快递|取件|配送|派送|物流/.test(item.label)) {
      lines.push(item.label + '电话：' + item.value)
    }
  }
  return lines
}

export class TaskCard {
  draft: Draft
  actions: Suggestion[] = []
  pickup: boolean
  constructor(draft: Draft) {
    this.draft = draft
    this.pickup = isPickup(draft.title) || draft.codes.length > 0
  }
}

export class CardList {
  tasks: TaskCard[] = []
  separate: Suggestion[] = []
}

// Assign an action only once. Ambiguous contacts remain independently accessible.
export function groupCards(drafts: Draft[], items: Suggestion[], facts: string[]): CardList {
  const list = new CardList()
  list.tasks = drafts.map((d: Draft) => new TaskCard(d))
  for (const item of items) {
    if (item.kind !== '取件码' || drafts.some((d: Draft) => d.codes.includes(item.value))) continue
    const d = new Draft()
    d.title = '取快递'
    d.codes = [item.value]
    d.place = item.label
    list.tasks.push(new TaskCard(d))
  }
  const pickups = list.tasks.filter((t: TaskCard) => t.pickup)
  for (const item of items) {
    if (item.kind === '取件码' || item.kind === '日程' || item.kind === '待核对') continue
    const delivery = item.kind === '手机号' && /驿站|快递|取件|配送|派送|物流/.test(item.label)
    const candidates = delivery ? pickups : list.tasks.filter((t: TaskCard) => !t.pickup)
    let matches = candidates.filter((t: TaskCard) => {
      const quote = t.draft.quote.replace(/\s/g,'')
      return t.draft.ai && quote.includes(item.value) && (!item.label || quote.includes(item.label))
    })
    if (delivery && pickups.length === 1) matches = pickups
    if (delivery && matches.length !== 1 && item.label.includes('驿站') && item.label !== '驿站') {
      matches = pickups.filter((t: TaskCard) => items.some((a: Suggestion) =>
        a.kind === '取件码' && a.label === item.label && t.draft.codes.includes(a.value)))
    }
    if (matches.length === 1) matches[0].actions.push(item)
    else list.separate.push(item)
  }
  for (const fact of facts) {
    if (!list.tasks.some((t: TaskCard) => t.draft.place === fact || t.draft.details.includes(fact)) &&
      !items.some((a: Suggestion) => a.label === fact)) list.separate.push(new Suggestion('关键信息',fact))
  }
  return list
}
