import { Plan } from './Agent'
import { Draft, Suggestion, TaskCard, groupCards, schedules, localDraft, displayTime, suggestions, timestamp, isPickup } from './Rules'

export function currentPlan(text: string, time: number, saved?: Plan): Plan {
  const plan: Plan = saved ? JSON.parse(JSON.stringify(saved)) as Plan : new Plan()
  const at = new Date(time)
  if (!plan.items.length) plan.items = suggestions(text,at)
  if (!plan.drafts.length) {
    plan.drafts = schedules(text,at)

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
  endTime?: string
  title?: string
  place?: string
  allDay?: boolean
  edits?: Decision[]
}

export class CardResult {
  answer: string = ''
  update: boolean = false
  calendar?: TaskCard
  copy?: Suggestion
}

function matchesTarget(q: string, plan: Plan, index: number): boolean {
  const ordinal = q.match(/第([一二三四五六七八九\d])(?:条|个|项|张)/)
  if (ordinal) return (Number(ordinal[1]) || '零一二三四五六七八九'.indexOf(ordinal[1])) === index+1
  const names = plan.drafts.filter((d: Draft) => q.includes(d.title) || (!!d.place && q.includes(d.place)))
  const chosen = plan.drafts[index]
  if (names.length === 1) return chosen === names[0]
  if (plan.drafts.length === 1) {
    if (/考试/.test(q) && !/考试/.test(chosen.title+chosen.quote)) return false
    if (/开会|会议/.test(q) && !/开会|会议|班会|例会/.test(chosen.title+chosen.quote)) return false
    return true
  }
  const choices = plan.drafts.filter((d: Draft) => {
    if (/快递|取件/.test(q)) return !!d.codes.length || isPickup(d.title)
    if (/开会|会议/.test(q)) return /开会|会议/.test(d.title)
    if (/约会|约定/.test(q)) return !isPickup(d.title) && !d.codes.length
    return false
  })
  if (choices.length) return choices.length === 1 && choices[0] === chosen
  return plan.focusIndex === index && /刚才|这条|这个|它|^(?:再|然后|添加到日历|地点改|时间改)/.test(q)
}

export function applyReply(raw: string, question: string, plan: Plan, now: Date = new Date()): CardResult {
  const result = new CardResult()
  let cmd: Decision
  try { cmd = JSON.parse(raw) as Decision } catch { throw new Error('invalid') }
  if (!cmd || typeof cmd.answer !== 'string') throw new Error('invalid')
  if (cmd.action === 'answer') {
    if (!cmd.answer.trim()) throw new Error('noAnswer')
    result.answer = cmd.answer.trim()
    return result
  }
  const noCalendar = /(?:不要|不用|无需|别|不必|不)(?:再|帮我)?(?:添加到?|加入|保存到?|写入|打开|加到|加进|加)?(?:系统)?(?:日历|日程)/g
  const editOnly = !!question.match(noCalendar)
  question = question.replace(noCalendar,'')
  if (cmd.action === 'batch') {
    const parts = question.split(/[，,;；。\n]/).filter((p: string) => !!p.trim())
    if (!cmd.edits || !Array.isArray(cmd.edits) || cmd.edits.length < 2 ||
      parts.length !== cmd.edits.length || parts.length > 5 || editOnly) throw new Error('target')
    const copy = JSON.parse(JSON.stringify(plan)) as Plan
    const ids: number[] = []
    const answers: string[] = []
    for (let i = 0; i < parts.length; i++) {
      const op = cmd.edits[i]
      if (!op || op.action !== 'edit' || ids.includes(op.index) || !/第[一二三四五六七八九\d][条个项张]/.test(parts[i])) throw new Error('target')
      ids.push(op.index)
      op.answer = ''
      const one = applyReply(JSON.stringify(op),parts[i],copy,now)
      if (!one.update) throw new Error('unclear')
      answers.push(one.answer)
    }
    plan.previousDrafts = plan.drafts
    plan.drafts = copy.drafts
    plan.focusIndex = -1
    plan.summary = ''
    result.update = true
    result.answer = answers.join('\n\n')
    return result
  }
  if (!Number.isInteger(cmd.index) || cmd.index < 0 || /不要|不用|别帮|先别|别改|别复制|不改|不加|无需|不必|假如|如果|是否|怎么操作|能否介绍/.test(question)) {
    throw new Error('unclear')
  }
  if (cmd.action === 'copy') {
    const item = plan.items[cmd.index]
    if (!item || !/复制|拷贝|剪贴板/.test(question) || !['手机号','取件码','网址','邮箱'].includes(item.kind)) throw new Error('unclear')
    if ((question.includes('取件码') && item.kind !== '取件码') ||
      (/手机|电话/.test(question) && item.kind !== '手机号') ||
      (/网址|链接/.test(question) && item.kind !== '网址') ||
      (question.includes('邮箱') && item.kind !== '邮箱')) throw new Error('unclear')
    const similar = plan.items.filter((a: Suggestion) => a.kind === item.kind)
    if (similar.length > 1) {
      const matches = similar.filter((a: Suggestion) => question.includes(a.value) || (!!a.label && question.includes(a.label)))
      if (matches.length !== 1 || item !== matches[0]) throw new Error('unclear')
    }
    result.copy = item
    return result
  }
  const d = plan.drafts[cmd.index]
  if (!d || !['edit','calendar'].includes(cmd.action)) throw new Error('unclear')
  if ((question.match(/第[一二三四五六七八九\d][个条项张]/g) || []).length > 1) throw new Error('target')
  if (!matchesTarget(question,plan,cmd.index)) throw new Error('target')
  const wantsCalendar = cmd.action === 'calendar' && !editOnly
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
  const target = question.split(/改到|改成|改为|调到|调整为|调整至|挪到|换到|设为/).pop() || question
  const local = localDraft(target,now)
  if (local.warning && (date || time || cmd.endTime)) throw new Error('unclear')
  if (date && local.date && date !== local.date) throw new Error('dateMismatch')
  if (wantsCalendar && /改到|改成|改为|调到|调整为|挪到/.test(question) &&
    ((local.clock && local.clock !== (time || d.clock)) || (local.date && local.date !== (date || d.date)))) throw new Error('unclear')
  if (time && local.clock && time !== local.clock) throw new Error('unclear')
  if ((time || date) && local.date && local.date !== (date || d.date)) throw new Error('dateMismatch')
  if (cmd.endTime && (!local.duration || !time || displayTime(local).slice(-5) !== cmd.endTime)) throw new Error('unclear')
  const changed = !!(date || time || place || title || allDay)
  if (changed && !/改|调|换|设|提前|推迟|延后|延迟|挪|变|定|纠正|更新|补|换成|移到|加上|添加|安排|全天|点|[:：]|明天|后天|周/.test(question)) throw new Error('unclear')
  if (!changed && !wantsCalendar) throw new Error('unclear')
  if (changed) plan.previousDrafts = JSON.parse(JSON.stringify(plan.drafts)) as Draft[]
  const previous = d.title + ' · ' + (d.date || '日期未定') + ' ' + displayTime(d) + (d.place ? ' · ' + d.place : '')
  if (date) d.date = date
  if (time || allDay) {
    d.clock = time
    d.period = ''
    if (allDay) d.duration = 0
    else if (local.duration) d.duration = local.duration
  }
  if ((date && d.warning.includes('日期')) || (time && !d.warning.includes('日期')) || (allDay && d.date)) d.warning = ''
  if (title) d.title = title
  if (place) d.place = place
  if (changed) plan.focusIndex = cmd.index
  result.update = changed
  if (changed) {
    d.edited = true
    plan.summary = ''
  }
  result.answer = (changed ? '卡片已更新' : '日程') + ' · ' + d.title + '\n' +
    (d.date || '日期未定') + '  ' + displayTime(d) + (d.place ? '\n' + d.place : '')
  if (changed) result.answer += '\n修改前：' + previous
  if (editOnly) result.answer += '\n仅修改卡片，未添加到日历。'
  if (wantsCalendar) {
    if (!d.date || d.warning) result.answer += '\n请补充或核对日期后再添加到日历。'
    else result.calendar = groupCards(plan.drafts,plan.items,plan.facts).tasks[cmd.index]
  }
  return result
}
