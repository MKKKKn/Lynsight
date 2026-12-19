import { analyze, CaptureAnalysis, reason } from './Service'
import { Plan } from './Agent'
import { ScheduleCard } from './ScheduleCard'
import { call } from '@kit.TelephonyKit'
import { pasteboard } from '@kit.BasicServicesKit'
import { common } from '@kit.AbilityKit'
import { suggestions, Suggestion, Draft, schedules, localDraft } from './Rules'

@Component
export struct QuickActions {
  @Prop @Watch('resetPlan') source: string
  @Prop @Watch('resetPlan') captureAnalysis: CaptureAnalysis | undefined = undefined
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
    const local = schedules(this.source)
    if (local.length) return local
    if (/取消|改到|推迟|改为|调整至/.test(this.source) || suggestions(this.source).length) return []
    return [localDraft(this.source)]
  }

  private items(): Suggestion[] {
    return this.plan.items.length ? this.plan.items : suggestions(this.source)
  }

  private other(): Suggestion[] {
    const items = this.items().filter((a: Suggestion) =>
      a.kind !== '日程' && a.kind !== '待核对' && a.kind !== '取件码')
    for (const fact of this.plan.facts) items.push(new Suggestion('关键信息',fact))
    return items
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
    if (capture && capture.source === this.source) this.decide(capture.answer)
  }

  aboutToDisappear(): void { this.version++ }

  private async decide(request?: Promise<Plan>): Promise<void> {
    if (this.running) return
    const token = ++this.version
    this.running = true
    this.feedback = '正在分析选区并核对本地时间…'
    this.plan = new Plan()
    try {
      const answer = await (request ?? analyze(this.source))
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
          Text(item.label ? item.kind + ' · ' + item.label : item.kind).fontColor('#54716B').fontSize(13)
          Text(item.value).fontColor('#183D38').fontSize(18).fontWeight(FontWeight.Medium)
          if (item.kind !== '待核对') {
            Row({ space: 8 }) {
              Button(item.kind === '取件码' ? '复制取件码' : '复制').fontSize(14)
                .backgroundColor('#DCEBE5').fontColor('#136655').onClick(() => { this.run(item, true) })
              if (item.kind === '手机号' || item.kind === '网址') {
                Button(item.kind === '网址' ? '打开网址' : '打开拨号盘')
                  .fontSize(14).backgroundColor('#136655').onClick(() => { this.run(item, false) })
              }
            }
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding(14).backgroundColor(Color.White).borderRadius(16)
  }

  build() {
    Column({ space: 10 }) {
      ForEach(this.items().filter((a: Suggestion) => a.kind === '取件码' &&
        !this.drafts().some((d: Draft) => d.codes.includes(a.value))), (code: Suggestion) => {
        this.card(code)
      }, (code: Suggestion) => code.value + code.label)
      ForEach(this.other(), (item: Suggestion) => {
        this.card(item)
      }, (item: Suggestion) => item.kind + item.value + item.label)
      ForEach(this.drafts(), (draft: Draft) => {
        ScheduleCard({ initial: draft, inFloat: this.inFloat })
      }, (draft: Draft,i: number) => JSON.stringify(draft) + i)
      Button(this.running ? '分析中…' : 'AI 分析选中文字').width('100%').backgroundColor('#136655')
        .enabled(!this.running && this.source.length <= 3000).onClick(() => { this.decide() })
      Text(this.source.length > 3000 ? '最多分析 3000 字符，请缩小选区。' : '选填密钥 · 点击后将选中文字和时间信息发给百炼，可能计费。')
        .fontSize(13).fontColor('#48655F')
      if (this.feedback) {
        Text(this.feedback).fontColor('#85561A').fontSize(14)
      }
      if (this.plan.summary) {
        Text(this.plan.summary).fontColor('#183D38').lineHeight(24).padding(14).backgroundColor('#DCF3E7').borderRadius(14)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).enabled(!this.busy)
  }
}
