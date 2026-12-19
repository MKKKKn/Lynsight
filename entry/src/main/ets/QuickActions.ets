import { Recent, updateRecord, readRecent } from './Recent'
import { analyze, CaptureAnalysis, reason } from './Service'
import { Plan } from './Agent'
import { ScheduleCard } from './ScheduleCard'
import { call } from '@kit.TelephonyKit'
import { pasteboard } from '@kit.BasicServicesKit'
import { common } from '@kit.AbilityKit'
import { suggestions, Suggestion, Draft, CardList, TaskCard, groupCards, schedules } from './Rules'

@Component
export struct QuickActions {
  @Prop @Watch('resetPlan') source: string
  @Prop @Watch('resetPlan') captureAnalysis: CaptureAnalysis | undefined = undefined
  @Prop recordTime: number = 0
  @Prop remember: boolean = false
  @Prop analysisFirst: boolean = false
  @Prop inFloat: boolean = false
  @State busy: boolean = false

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message })
  }

  private async run(item: Suggestion, copy: boolean): Promise<void> {
    if (this.busy) return
    this.busy = true
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext
      if (copy) {
        await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN,item.value))
        this.toast('已复制' + item.kind)
      } else if (item.kind === '手机号') {
        await call.makeCall(item.value)
      } else if (item.kind === '网址') {
        await context.startAbility({ action: 'ohos.want.action.viewData', uri: item.value,
          entities: ['entity.system.browsable'] })
      }
    } catch {
      this.toast(copy ? '复制失败，请重试' : '无法打开对应的系统应用，请复制后手动处理')
    } finally {
      this.busy = false
    }
  }


  private drafts(): Draft[] {
    if (this.plan.drafts.length) return this.plan.drafts
    const at = this.recordTime ? new Date(this.recordTime) : new Date()
    const local = schedules(this.source,at)
    return local
  }

  private items(): Suggestion[] {
    return this.plan.items.length ? this.plan.items : suggestions(this.source)
  }

  private cards(): CardList {
    return groupCards(this.drafts(),this.items(),this.plan.facts)
  }

  @StorageProp('scanHistory') @Watch('syncRecent') records: Recent[] = []
  private syncRecent(): void {
    const row = this.records.find((r: Recent) => r.time === this.recordTime)
    if (this.remember && row && row.text === this.source && row.plan) {
      this.plan = row.plan
      this.feedback = ''
    }
  }

  @State plan: Plan = new Plan()
  @State running: boolean = false
  @State feedback: string = ''
  private version: number = 0

  private resetPlan(): void {
    this.version++
    this.plan = new Plan()
    this.feedback = ''
    this.running = false
    this.useCaptureAnalysis()
  }

  aboutToAppear(): void { this.useCaptureAnalysis() }

  private useCaptureAnalysis(): void {
    const capture = this.captureAnalysis
    if (this.remember || this.inFloat) {
      const last = readRecent(this.getUIContext().getHostContext()!,this.recordTime)
      if (last.text === this.source && last.plan) {
        this.plan = last.plan
        return
      }
    }
    if (capture && capture.source === this.source) this.decide(capture.answer)
  }

  aboutToDisappear(): void { this.version++ }

  private async decide(request?: Promise<Plan>): Promise<void> {
    if (this.running) return
    const token = ++this.version
    this.running = true
    this.feedback = '正在分析选区并核对本地时间…'
    try {
      const text = this.source
      const ctx = this.getUIContext().getHostContext()!
      const save = this.remember || this.inFloat
      const id = this.recordTime || (save ? readRecent(ctx).time : 0)
      const snapshot = id ? JSON.stringify(readRecent(ctx,id).plan) : ''
      const answer = await (request ?? analyze(text,id))
      if (!request && id && snapshot !== JSON.stringify(readRecent(ctx,id).plan)) {
        if (this.version === token) {
          this.plan = readRecent(ctx,id).plan ?? new Plan()
          this.feedback = '卡片已变更，保留当前修改。'
        }
        return
      }
      if (save && !request && id && readRecent(ctx,id).text === text) updateRecord(ctx,id,answer)
      if (this.version !== token) return
      this.plan = answer
      this.feedback = ''
    } catch (e) {
      if (this.version === token) this.feedback = reason(e as Error) + ' 本地功能可用。'
    } finally {
      if (this.version === token) this.running = false
    }
  }

  @Builder
  card(item: Suggestion) {
        Column({ space: 8 }) {
          Text(item.label ? item.kind + ' · ' + item.label : item.kind).fontColor('#606269').fontSize(13)
          Text(item.value).fontColor('#191A1D').fontSize(18).fontWeight(FontWeight.Medium)
          if (item.kind !== '待核对') {
            Row({ space: 8 }) {
              Button(item.kind === '取件码' ? '复制取件码' : '复制').fontSize(14)
                .backgroundColor('#E7E8EC').fontColor('#191A1D').onClick(() => { this.run(item, true) })
              if (item.kind === '手机号' || item.kind === '网址') {
                Button(item.kind === '网址' ? '打开网址' : '打开拨号盘')
                  .fontSize(14).backgroundColor('#191A1D').onClick(() => { this.run(item, false) })
              }
            }
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding(14).backgroundColor(Color.White).borderRadius(16)
  }

  @Builder
  analysisPanel() {
    Column({space:7}) {
      if (this.analysisFirst || this.inFloat) {
        Row({space:8}) {
          Image($r('app.media.ui_spark')).width(18).height(18)
          Text('AI 分析').fontColor('#191A1D').fontSize(16).fontWeight(FontWeight.Bold)
          Blank()
          Button(this.running ? '分析中…' : this.plan.summary ? '重新分析' : '开始分析')
            .height(33).fontSize(14).fontColor(Color.White).backgroundColor('#191A1D')
            .enabled(!this.running && this.source.length <= 3000).onClick(() => { this.decide() })
        }.width('100%')
      } else {
        Button(this.running ? '分析中…' : this.plan.summary ? '重新分析' : 'AI 分析选中文字').width('100%').backgroundColor('#191A1D')
          .enabled(!this.running && this.source.length <= 3000).onClick(() => { this.decide() })
      }
      Text(this.source.length > 3000 ? '最多分析 3000 字符，请缩小选区。' : this.analysisFirst || this.inFloat ? '分析会将所选文字和时间发给百炼，可能计费。' : '选填密钥 · 点击后将选中文字和时间信息发给百炼，可能计费。')
        .fontSize(this.analysisFirst || this.inFloat ? 12 : 13).fontColor('#606269')
      if (this.feedback) {
        Text(this.feedback).fontColor('#606269').fontSize(14)
      }
      if (this.plan.summary) {
        Text(this.plan.summary).fontColor('#191A1D').lineHeight(24).padding(14).backgroundColor('#E7E8EC').borderRadius(14)
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    Column({ space: 10 }) {
      if (this.analysisFirst || this.inFloat) {
        this.analysisPanel()
      }
      ForEach(this.cards().tasks, (task: TaskCard, i: number) => {
        ScheduleCard({ initial: task.draft, ordinal: i+1, recordTime:this.recordTime, inFloat: this.inFloat, actions: task.actions,
          runAction: (item: Suggestion, copy: boolean) => { this.run(item,copy) } })
      }, (task: TaskCard,i: number) => JSON.stringify(task) + i)
      ForEach(this.cards().separate, (item: Suggestion) => {
        this.card(item)
      }, (item: Suggestion) => item.kind + item.value + item.label)
      if (!this.analysisFirst && !this.inFloat) {
        this.analysisPanel()
      }
    }.width('100%').alignItems(HorizontalAlign.Start).enabled(!this.busy)
  }
}
