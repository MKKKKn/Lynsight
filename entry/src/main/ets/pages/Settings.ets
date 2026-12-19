import { ExpandableNote } from '../ExpandableNote'
import { common } from '@kit.AbilityKit'
import { autoAnalyze, preferComputer, recognitionOption, saveRecognitionOption } from '../RecognitionSettings'
import { configured, saveKey, removeKey, testKey, reason } from '../Service'

@Entry
@Component
struct Settings {
  @State draft: string = ''
  @State saved: boolean = false
  @State busy: boolean = false
  @State note: string = ''

  @State computerFirst: boolean = false
  @State automaticAI: boolean = false

  private context(): common.Context {
    return this.getUIContext().getHostContext() as common.Context
  }

  private async updateOption(key: string, enabled: boolean): Promise<void> {
    if (key === preferComputer) this.computerFirst = enabled
    else this.automaticAI = enabled
    this.busy = true
    try {
      await saveRecognitionOption(this.context(), key, enabled)
      this.note = ''
    } catch {
      if (key === preferComputer) this.computerFirst = !enabled
      else this.automaticAI = !enabled
      this.note = '无法保存识屏设置，请重试。'
    } finally {
      this.busy = false
    }
  }

  aboutToAppear(): void {
    try {
      this.computerFirst = recognitionOption(this.context(), preferComputer)
      this.automaticAI = recognitionOption(this.context(), autoAnalyze)
    } catch {
      this.note = '无法读取识屏设置。'
    }
    configured().then((exists: boolean) => { this.saved = exists })
      .catch(() => { this.note = '安全存储不可用，仍可使用本地模式。' })
  }

  private async apply(op: string): Promise<void> {
    if (this.busy) return
    const key = this.draft.trim()
    if (op !== 'delete' && key && (!/^sk-[a-zA-Z0-9_-]+$/.test(key) || key.length > 512)) {
      this.note = '请填写完整的 sk- 开头的百炼密钥。'
      return
    }
    this.busy = true
    this.note = '处理中…'
    try {
      if (op === 'delete') {
        await removeKey()
        this.saved = false
        this.note = '已移除密钥，AI 分析需要重新配置密钥。'
      } else if (op === 'test') {
        await testKey(key)
        this.note = key ? '连接成功。请点击保存以使用此密钥。' : '已保存的密钥连接成功。'
        return
      } else {
        await saveKey(key)
        this.saved = true
        this.note = '已保存 API Key。'
      }
      this.draft = ''
    } catch (e) {
      this.note = op === 'test' ? reason(e as Error) : '安全存储操作失败，请重试。'
    } finally { this.busy = false }
  }

  build() {
    Scroll() {
      Column({ space: 18 }) {
        Button('‹ 返回').onClick(() => this.getUIContext().getRouter().back()).backgroundColor('#E7E8EC').fontColor('#191A1D')
        Text('AI 服务与识别偏好').fontSize(28).fontWeight(FontWeight.Bold).fontColor('#191A1D')
        Text(this.saved ? '● 已保存密钥' : '○ 本地模式 · 无需密钥').fontColor('#191A1D')
        Column({ space: 16 }) {
          Text('阿里云百炼 · 北京地域').fontWeight(FontWeight.Bold).fontSize(18)
          Text('qwen-plus   /   dashscope.aliyuncs.com').fontSize(14).fontColor('#606269')
          TextInput({ text: this.draft, placeholder: this.saved ? '输入新 API Key 可替换' : 'API Key（选填）' })
            .type(InputType.Password).enableAutoFill(false).onChange((v: string) => { this.draft = v; this.note = '' })
          Row({ space: 10 }) {
            Button('测试连接').layoutWeight(1).enabled(this.saved || !!this.draft.trim()).backgroundColor('#E7E8EC')
              .fontColor('#191A1D').onClick(() => { this.apply('test') })
            Button('保存密钥').layoutWeight(1).enabled(!!this.draft.trim()).backgroundColor('#191A1D').onClick(() => { this.apply('save') })
          }
          if (this.saved) {
            Button('移除已存密钥').backgroundColor('#E7E8EC').fontColor('#606269').onClick(() => { this.apply('delete') })
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding(18).backgroundColor(Color.White).borderRadius(20)
        Text(this.note).fontColor('#191A1D')
        Text('密钥存入鸿蒙安全存储。保存不会联网。测试连接会发送一条测试消息。AI 分析会发送所选文字、本地时间和规则候选，不发送图片。每次分析最多两次模型请求，可能产生费用。')
          .fontColor('#606269').fontSize(15).lineHeight(25)
        Column({ space: 12 }) {
          Text('识别偏好').fontWeight(FontWeight.Bold).fontSize(18)
          Row() {
            Text('优先使用电脑 OCR').layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.computerFirst }).selectedColor('#191A1D')
              .onChange((enabled: boolean) => { this.updateOption(preferComputer, enabled) })
          }.width('100%')
          ExpandableNote({
            preview: '需要在 Windows 启动 StartOCR.cmd，并保持 HDC 调试连接。',
            detail: '在 Windows 启动 tools/StartOCR.cmd，并保持 HDC 调试连接。识屏图片通过 HDC 交给本机离线识别。电脑识别失败或没有文字时会尝试鸿蒙 OCR。'
          })
          Row() {
            Text('识屏成功后自动 AI 分析').layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.automaticAI }).selectedColor('#191A1D')
              .onChange((enabled: boolean) => { this.updateOption(autoAnalyze, enabled) })
          }.width('100%')
          Text('需要 API Key。自动分析会向百炼发送选区文字（全屏识别时发送全文），最多 3000 字符。每次最多两次请求，可能计费。')
            .fontSize(14).fontColor('#606269').lineHeight(21)
        }.width('100%').alignItems(HorizontalAlign.Start).padding(18).backgroundColor(Color.White).borderRadius(20)
      }.padding({ top: 28, left: 20, right: 20, bottom: 48 }).alignItems(HorizontalAlign.Start).width('100%').enabled(!this.busy)
    }.height('100%').backgroundColor('#F3F4F6').align(Alignment.Top)
  }
}
