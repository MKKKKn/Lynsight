import { Recent, calendarStatus, saveReceipt } from './Recent'
import { pasteboard } from '@kit.BasicServicesKit'
import { CaptureCommand } from './Scan'
import { calendarManager } from '@kit.CalendarKit'
import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { Suggestion, isPickup, Draft, calendarRange, calendarNotes, displayTime } from './Rules'

const graphite = '#191A1D'
const pale = '#E7E8EC'

export function loadTodos(ctx: common.Context): string[] {
  const db = preferences.getPreferencesSync(ctx, { name: 'agenda' })
  return JSON.parse(db.getSync('todos','[]') as string) as string[]
}

async function writeTodos(ctx: common.Context, items: string[]): Promise<void> {
  const db = preferences.getPreferencesSync(ctx, { name: 'agenda' })
  await db.put('todos',JSON.stringify(items))
  await db.flush()
  AppStorage.setOrCreate('agendaItems',items)
}

@Component
export struct TodoList {
  @StorageLink('agendaItems') items: string[] = []
  aboutToAppear(): void {
    try { this.items = loadTodos(this.getUIContext().getHostContext()!) }
    catch { this.getUIContext().getPromptAction().showToast({message:'读取待办失败'}) }
  }
  build() {
    if (this.items.length) {
      Column({space:12}) {
        Text('本地待办 · ' + this.items.length).fontColor(graphite).fontWeight(FontWeight.Bold)
        ForEach(this.items,(item: string) => {
          Row({space:8}) {
            Text(item).layoutWeight(1).fontColor('#191A1D')
            Button('完成').fontSize(14).backgroundColor(graphite).onClick(async () => {
              try {
                await writeTodos(this.getUIContext().getHostContext()!,this.items.filter((v: string) => v !== item))
              } catch { this.getUIContext().getPromptAction().showToast({message:'更新待办失败'}) }
            })
          }.width('100%')
        }, (item: string) => item)
      }.width('100%').alignItems(HorizontalAlign.Start).padding(14).backgroundColor(Color.White).borderRadius(16)
    }
  }
}

function notes(d: Draft, actions: Suggestion[]): string {
  const lines = [calendarNotes(d)]
  for (const item of actions) {
    if (!lines.join('').replace(/\s/g,'').includes(item.value)) {
      lines.push((item.label || item.kind) + '：' + item.value)
    }
  }
  return lines.filter((line: string) => !!line).join('\n')
}

// Card clicks and chat share the same lock, checks and system editor.
let opening = false
export async function addToCalendar(ctx: common.UIAbilityContext, d: Draft, actions: Suggestion[],
  ui: UIContext, recordTime: number, fromChat: boolean = false): Promise<string> {
  if (opening) return '已有日程正在处理，请勿重复操作。'
  opening = true
  try {
    const range = calendarRange(d)
    const status = calendarStatus(AppStorage.get<Recent[]>('scanHistory') ?? [],recordTime,d)
    const warnings: string[] = []
    if (status === '已添加') warnings.push('这张卡片已添加过。再次保存会新建日程。')
    if (status === '可能重复') warnings.push('其他记录中有相同的日程，可能重复。')
    if (status === '已修改') warnings.push('原日程仍在系统日历中。继续将另建一条，不会修改原日程。')
    if (range.past) warnings.push('该时间已经过去，请核对日期。')
    if (!d.date) warnings.push('没有确定日期，编辑器会暂选今天。')
    if (d.warning) warnings.push(d.warning)
    if (warnings.length) {
      if (fromChat) return warnings.join(' ') + ' 请在卡片上核对后操作。'
      const selection = await ui.getPromptAction().showDialog({
        title: '请核对日程', message: d.title + '\n' + (d.date || '日期待定') + '  ' + displayTime(d) + '\n\n' + warnings.join('\n'),
        buttons: [{text:'取消',color:'#606269'},{text:'继续新建',color:'#191A1D'}]
      }).catch(() => undefined)
      if (selection?.index !== 1) return '已取消，未新建日程'
    }
    const event: calendarManager.Event = {
      type: calendarManager.EventType.NORMAL, title: d.title, startTime: range.start,
      endTime: range.end, isAllDay: range.allDay,
      description: notes(d,actions), location: { location: d.place }
    }
    const id = await calendarManager.getCalendarManager(ctx).editEvent(event)
    if (!(id > 0)) return '未保存日程'
    saveReceipt(ctx,recordTime,d,id)
    return '已保存到系统日历'
  } finally { opening = false }
}

@Component
export struct ScheduleCard {
  initial: Draft = new Draft()
  ordinal: number = 0
  @Prop recordTime: number = 0
  @StorageProp('scanHistory') records: Recent[] = []
  private status(): string {
    return calendarStatus(this.records,this.recordTime,this.initial)
  }
  actions: Suggestion[] = []
  runAction: (item: Suggestion, copy: boolean) => void = () => {}

  @Prop inFloat: boolean = false
  @State busy: boolean = false
  @State note: string = ''

  private async openCalendar(): Promise<void> {
    if (this.busy) return
    this.busy = true
    this.note = ''
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      if (this.inFloat) {
        const command = LocalStorage.getShared()?.get<CaptureCommand>('floatCapture')
        if (!command) throw new Error('闪控窗未就绪')
        await command.prepareCalendar()
      }
      this.note = await addToCalendar(ctx,this.initial,this.actions,this.getUIContext(),this.recordTime)
    } catch {
      this.note = '无法打开系统日历，请检查设备是否支持日历服务。'
    } finally { this.busy = false }
  }

  build() {
    Column({space:10}) {
      Row({space:8}) {
        Text(this.ordinal + ' · ' + (isPickup(this.initial.title) || this.initial.codes.length ? '取件' : '日程'))
          .fontColor(graphite).fontSize(13).fontWeight(FontWeight.Medium)
          .padding({left:9,right:9,top:4,bottom:4}).backgroundColor(pale).borderRadius(8)
        Text(this.initial.title).fontSize(19).fontWeight(FontWeight.Bold).fontColor('#191A1D').layoutWeight(1)
      }.width('100%')
      ForEach(this.initial.codes, (code: string) => {
        Row({space:8}) {
          Text('取件码  ' + code).fontSize(21).fontWeight(FontWeight.Bold).fontColor(graphite).layoutWeight(1)
          Button('复制').fontSize(14).backgroundColor(pale).fontColor(graphite).onClick(async () => {
            try {
              await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN,code))
              this.note = '取件码已复制'
            } catch { this.note = '复制失败，请重试' }
          })
        }.width('100%')
      }, (code: string) => code)
      ForEach(this.actions, (item: Suggestion) => {
        Column({space:6}) {
          Text(item.label || item.kind).fontSize(13).fontColor('#606269')
          Row({space:6}) {
            Text(item.value).fontSize(16).fontWeight(FontWeight.Medium).fontColor('#191A1D').layoutWeight(1)
            Button('复制').height(32).fontSize(13).backgroundColor(pale).fontColor(graphite)
              .onClick(() => this.runAction(item,true))
            if (item.kind === '手机号' || item.kind === '网址') {
              Button(item.kind === '手机号' ? '拨号' : '打开').height(32).fontSize(13)
                .backgroundColor(graphite).onClick(() => this.runAction(item,false))
            }
          }.width('100%')
        }.width('100%').alignItems(HorizontalAlign.Start).padding(10).backgroundColor('#F3F4F6').borderRadius(12)
      }, (item: Suggestion) => item.kind + item.value)
      ForEach(this.initial.details.filter((line: string) =>
        !this.actions.some((item: Suggestion) => line.includes(item.value))), (detail: string) => {
        Text(detail).fontSize(16).fontColor(graphite).copyOption(CopyOptions.LocalDevice)
      }, (detail: string) => detail)
      Text((this.initial.date || '日期未定（暂选今天）') + '  ·  ' +
        displayTime(this.initial))
        .fontSize(16).fontColor(graphite)
      if (this.initial.place) {
        Text(this.initial.place).fontSize(15).fontColor('#606269')
      }
      if (this.initial.warning) {
        Text(this.initial.warning).fontColor('#606269').fontSize(14)
      }
      if (this.status() === '已修改') {
        Text('卡片已修改，系统日历中的原日程未变').fontSize(13).fontColor('#606269')
      }
      if (calendarRange(this.initial).past) {
        Text('时间已过，请核对日期').fontSize(13).fontColor('#606269')
      }
      Button(this.status() === '已添加' ? '已添加到日历 · 再次新建' :
        this.status() === '可能重复' ? '可能重复 · 核对日程' :
        this.status() === '已修改' ? '按修改后的内容新建' : '添加到系统日历').width('100%').backgroundColor(graphite).enabled(!this.busy)
        .onClick(() => { this.openCalendar() })
      if (this.note) {
        Text(this.note).fontColor('#606269').fontSize(13)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(14).backgroundColor(Color.White).borderRadius(16)
  }
}
