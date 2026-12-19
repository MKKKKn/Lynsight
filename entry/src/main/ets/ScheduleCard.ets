import { pasteboard } from '@kit.BasicServicesKit'
import { CaptureCommand } from './Scan'
import { calendarManager } from '@kit.CalendarKit'
import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { Suggestion, isPickup, Draft, dateText, calendarNotes, timestamp } from './Rules'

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

export async function addToCalendar(ctx: common.UIAbilityContext, d: Draft, actions: Suggestion[]): Promise<string> {
  const date = d.date || dateText(new Date())
  const allDay = !d.clock
  const start = allDay ? Date.parse(date + 'T00:00:00Z') : timestamp(date, d.clock)
  if (!Number.isFinite(start)) {
    return '无法解析日期，请检查选中文字'
  }
  const event: calendarManager.Event = {
    type: calendarManager.EventType.NORMAL, title: d.title, startTime: start,
    endTime: allDay ? start + 86400000 - 1 : start + 3600000, isAllDay: allDay,
    description: notes(d,actions), location: { location: d.place }
  }
  const id = await calendarManager.getCalendarManager(ctx).editEvent(event)
  return id > 0 ? '已保存到系统日历' : '未保存日程'
}

@Component
export struct ScheduleCard {
  initial: Draft = new Draft()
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
      this.note = await addToCalendar(ctx,this.initial,this.actions)
    } catch {
      this.note = '无法打开系统日历，请检查设备是否支持日历服务。'
    } finally { this.busy = false }
  }

  build() {
    Column({space:10}) {
      Row({space:8}) {
        Text(isPickup(this.initial.title) || this.initial.codes.length ? '取件' : '日程')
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
        (this.initial.clock || (this.initial.period ? this.initial.period + '，暂设全天' : '全天')))
        .fontSize(16).fontColor(graphite)
      if (this.initial.place) {
        Text(this.initial.place).fontSize(15).fontColor('#606269')
      }
      if (this.initial.warning) {
        Text(this.initial.warning).fontColor('#606269').fontSize(14)
      }
      Button('添加到系统日历').width('100%').backgroundColor(graphite).enabled(!this.busy)
        .onClick(() => { this.openCalendar() })
      if (this.note) {
        Text(this.note).fontColor('#606269').fontSize(13)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(14).backgroundColor(Color.White).borderRadius(16)
  }
}
