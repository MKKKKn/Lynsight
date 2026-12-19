import { pasteboard } from '@kit.BasicServicesKit'
import { CaptureCommand } from './Scan'
import { calendarManager } from '@kit.CalendarKit'
import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { Draft, dateText, calendarNotes, timestamp } from './Rules'

const green = '#136655'
const pale = '#DCEBE5'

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
        Text('本地待办 · ' + this.items.length).fontColor(green).fontWeight(FontWeight.Bold)
        ForEach(this.items,(item: string) => {
          Row({space:8}) {
            Text(item).layoutWeight(1).fontColor('#183D38')
            Button('完成').fontSize(14).backgroundColor(green).onClick(async () => {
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

@Component
export struct ScheduleCard {
  initial: Draft = new Draft()
  @Prop inFloat: boolean = false
  @State busy: boolean = false
  @State note: string = ''

  private async openCalendar(): Promise<void> {
    if (this.busy) return
    this.busy = true
    this.note = ''
    try {
      const d = this.initial
      const date = d.date || dateText(new Date())
      const allDay = !d.clock
      const start = allDay ? Date.parse(date + 'T00:00:00Z') : timestamp(date, d.clock)
      if (!Number.isFinite(start)) {
        this.note = '无法解析日期，请检查选中文字'
        return
      }
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      const event: calendarManager.Event = {
        type: calendarManager.EventType.NORMAL, title: d.title, startTime: start,
        endTime: allDay ? start + 86400000 - 1 : start + 3600000, isAllDay: allDay,
        description: calendarNotes(d), location: { location: d.place }
      }
      if (this.inFloat) {
        const command = LocalStorage.getShared()?.get<CaptureCommand>('floatCapture')
        if (!command) throw new Error('闪控窗未就绪')
        await command.prepareCalendar()
      }
      const id = await calendarManager.getCalendarManager(ctx).editEvent(event)
      this.note = id > 0 ? '已保存到系统日历' : '未保存日程'
    } catch {
      this.note = '无法打开系统日历，请检查设备是否支持日历服务。'
    } finally { this.busy = false }
  }

  build() {
    Column({space:10}) {
      Text(this.initial.title).fontSize(20).fontWeight(FontWeight.Bold).fontColor('#183D38')
      ForEach(this.initial.codes, (code: string) => {
        Row({space:8}) {
          Text('取件码  ' + code).fontSize(18).fontWeight(FontWeight.Bold).fontColor(green).layoutWeight(1)
          Button('复制').fontSize(14).backgroundColor(pale).fontColor(green).onClick(async () => {
            try {
              await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN,code))
              this.note = '取件码已复制'
            } catch { this.note = '复制失败，请重试' }
          })
        }.width('100%')
      }, (code: string) => code)
      ForEach(this.initial.details, (detail: string) => {
        Text(detail).fontSize(16).fontColor(green).copyOption(CopyOptions.LocalDevice)
      }, (detail: string) => detail)
      Text((this.initial.date || '日期未定（暂选今天）') + '  ·  ' +
        (this.initial.clock || (this.initial.period ? this.initial.period + '，暂设全天' : '全天')))
        .fontSize(16).fontColor(green)
      if (this.initial.place) {
        Text(this.initial.place).fontSize(15).fontColor('#48655F')
      }
      if (this.initial.warning) {
        Text(this.initial.warning).fontColor('#85561A').fontSize(14)
      }
      Button('添加到系统日历').width('100%').backgroundColor(green).enabled(!this.busy)
        .onClick(() => { this.openCalendar() })
      Text(this.note || '在系统日历中调整时间并保存').fontColor('#48655F').fontSize(13)
    }.width('100%').alignItems(HorizontalAlign.Start).padding(14).backgroundColor(Color.White).borderRadius(16)
  }
}
