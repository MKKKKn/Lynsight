import { Plan } from './Agent'
import { Draft, Suggestion, TaskCard, groupCards, schedules, localDraft, suggestions, timestamp, isPickup } from './Rules'

export function currentPlan(text: string, time: number, saved?: Plan): Plan {
  const plan: Plan = saved ? JSON.parse(JSON.stringify(saved)) as Plan : new Plan()
  const at = new Date(time)
  if (!plan.items.length) plan.items = suggestions(text,at)
  if (!plan.drafts.length) {
    plan.drafts = schedules(text,at)
    if (!plan.drafts.length && !plan.items.length && !/取消|改到|推迟|改为|调整至/.test(text)) {
      plan.drafts = [localDraft(text,at)]
    }
  }
  plan.drafts = groupCards(plan.drafts,plan.items,plan.facts).tasks.map((t: TaskCard) => t.draft)
  return plan
}

interface Decision {
  answer: string
  action: string
  index: number
  date?: string
  time?: string
  title?: string
  place?: string
  allDay?: boolean
}

export class CardResult {
  answer: string = ''
  update: boolean = false
  calendar?: TaskCard
  copy?: Suggestion
}

export function applyReply(raw: string, question: string, plan: Plan): CardResult {
  const result = new CardResult()
  let cmd: Decision
  try { cmd = JSON.parse(raw) as Decision } catch { throw new Error('invalid') }
  if (!cmd || typeof cmd.answer !== 'string') throw new Error('invalid')
  if (cmd.action === 'answer') {
    if (!cmd.answer.trim()) throw new Error('noAnswer')
    result.answer = cmd.answer.trim()
    return result
  }
  if (!Number.isInteger(cmd.index) || cmd.index < 0 || /不要|不用|别帮|先别|无需|不必|假如|如果|是否|怎么操作/.test(question)) {
    throw new Error('unclear')
  }
  if (cmd.action === 'copy') {
    const item = plan.items[cmd.index]
    if (!item || !/复制|拷贝|剪贴板/.test(question) || !['手机号','取件码','网址','邮箱'].includes(item.kind)) throw new Error('unclear')
    if ((question.includes('取件码') && item.kind !== '取件码') ||
      (/手机|电话/.test(question) && item.kind !== '手机号') ||
      (/网址|链接/.test(question) && item.kind !== '网址') ||
      (question.includes('邮箱') && item.kind !== '邮箱')) throw new Error('unclear')
    result.copy = item
    return result
  }
  const d = plan.drafts[cmd.index]
  if (!d || !['edit','calendar'].includes(cmd.action)) throw new Error('unclear')
  const wantsCalendar = cmd.action === 'calendar'
  if (wantsCalendar && !/(添加|加入|加进|加到|写入|存入|保存|导入|打开|创建|记到|放入|放到|安排).{0,16}(日历|日程)|日历.{0,8}(添加|新建|创建|加上|记录)/.test(question)) throw new Error('unclear')
  if (/约会|会议|开会/.test(question) && isPickup(d.title)) throw new Error('unclear')
  if (/快递|取件/.test(question) && !isPickup(d.title) && !d.codes.length) throw new Error('unclear')
  const date = cmd.date ?? ''
  const time = cmd.time ?? ''
  const title = cmd.title ?? ''
  const place = cmd.place ?? ''
  if ([date,time,title,place].some((v: string) => typeof v !== 'string') ||
    (date && !Number.isFinite(timestamp(date,'00:00'))) ||
    (time && !Number.isFinite(timestamp('2026-01-01',time))) ||
    (title && (!title.trim() || title.length > 80 || !question.includes(title))) ||
    (place && (!place.trim() || place.length > 120 || !question.includes(place)))) throw new Error('unclear')
  const allDay = cmd.allDay === true
  if ((allDay && (!question.includes('全天') || time)) ||
    (date && date !== d.date && !/天|周|星期|月|日|号|后年|明年|礼拜|[-/]/.test(question)) ||
    (time && time !== d.clock && !/点|时|分|[:：]|中午|正午|午夜|提前|推迟/.test(question))) throw new Error('unclear')
  const changed = !!(date || time || place || title || allDay)
  if (changed && !/改|调|换|设|提前|推迟|延后|延迟|挪|变|定|纠正|更新|补|换成|移到|加上|添加|安排|全天|点|[:：]|明天|后天|周/.test(question)) throw new Error('unclear')
  if (!changed && !wantsCalendar) throw new Error('unclear')
  if (time && /下午|上午|凌晨|晚上/.test(question)) {
    const local = suggestions(question).find((a: Suggestion) => a.kind === '日程' && a.value.includes(':'))
    if (local && local.value.slice(-5) !== time) throw new Error('unclear')
  }
  if (date) d.date = date
  if (time || allDay) {
    d.clock = time
    d.period = ''
  }
  if (date || time || allDay) d.warning = ''
  if (title) d.title = title
  if (place) d.place = place
  result.update = changed
  if (changed) {
    d.edited = true
    plan.summary = ''
  }
  result.answer = (changed ? '卡片已更新' : '日程') + ' · ' + d.title + '\n' +
    (d.date || '日期未定') + '  ' + (d.clock || d.period || '全天') + (d.place ? '\n' + d.place : '')
  if (wantsCalendar) {
    if (!d.date || d.warning) result.answer += '\n请补充或核对日期后再添加到日历。'
    else result.calendar = groupCards(plan.drafts,plan.items,plan.facts).tasks[cmd.index]
  }
  return result
}
