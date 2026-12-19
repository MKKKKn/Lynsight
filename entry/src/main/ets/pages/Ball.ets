import { ExpandableNote } from '../ExpandableNote'
import { OcrPreview } from '../OcrPreview'
import { currentPlan, applyReply } from '../CardCommand'
import { Turn } from '../Conversation'
import { askRecent, reason } from '../Service'
import { Recent, loadHistory, recordTitle, writeRecent, updateRecord, deleteRecord } from '../Recent'
import { configured } from '../Service'
import { saveRecognitionOption } from '../RecognitionSettings'
import { autoAnalyze, preferComputer, recognitionOption } from '../RecognitionSettings'
import { CaptureAnalysis } from '../Service'
import { CropView } from '../CropView'
import { Box } from '../Geometry'
import { TodoList, addToCalendar } from '../ScheduleCard'
import { QuickActions } from '../QuickActions'
import { floatView, floatingBall, screenshot } from '@kit.ArkUI'
import { image } from '@kit.ImageKit'
import { pasteboard } from '@kit.BasicServicesKit'
import { CaptureCommand, recognize, Region, desktopText, releaseInput, checkOcr, describeOcrError } from '../Scan'
import { OcrHealth } from '../OcrPolicy'
import { deviceInfo } from '@kit.BasicServicesKit'
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'

const permission: Permissions = 'ohos.permission.USE_FLOAT_BALL'
const capturePermission: Permissions = 'ohos.permission.CUSTOM_SCREEN_CAPTURE'
const graphite = '#191A1D'
const pale = '#E7E8EC'
const ink = '#191A1D'

@Entry
@Component
struct Ball {
  @State tab: number = 0
  @State detail: number = -1
  @State expanded: boolean = false
  @State editing: boolean = false
  @State hasKey: boolean = false
  @State autoAI: boolean = false
  @State saving: boolean = false
  @StorageLink('scanHistory') @Watch('syncHistory') records: Recent[] = []
  @State recent: Recent = new Recent()
  @State previewId: number = 0
  @StorageLink('recentFailure') failure: boolean = false
  @State original: image.PixelMap | undefined = undefined
  @State cropError: string = ''
  @State partial: boolean = false
  @State nativeReady: boolean = false
  @State nativeOn: boolean = false
  @State nativeNote: string = ''
  private view: floatView.FloatViewController | undefined = undefined
  @State returnBack: boolean = false
  private restarting: boolean = false
  private backAfterResume: boolean = false
  @State popup: boolean = false
  @State captureAnalysis: CaptureAnalysis | undefined = undefined
  private popupScroll: Scroller = new Scroller()
  @State supported: boolean = false
  @State granted: boolean = false
  @State active: boolean = false
  @State pending: boolean = false
  @State count: number = 0
  @State allowed: boolean = false
  @State taking: boolean = false
  @State preview: image.PixelMap | undefined = undefined
  @State status: string = '点击识屏'
  @State reading: boolean = false
  @State result: string = ''
  @State message: string = ''
  @State lines: Region[] = []
  @State boxes: Region[] = []
  @State picked: number[] = []
  @State byLine: boolean = false
  @State ratio: number = 0.5
  @State showActions: boolean = false
  @State listMode: boolean = false
  private readingMap?: image.PixelMap
  private session: number = 0
  @State note: string = ''
  private ctrl?: floatingBall.FloatingBallController
  private manager = abilityAccessCtrl.createAtManager()

  private context(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext
  }

  aboutToAppear(): void {
    this.records = loadHistory(this.context())
    this.refresh()
    try {
      this.nativeReady = deviceInfo.sdkApiVersion >= 26 && floatView.isFloatViewEnabled()
      this.nativeOn = this.nativeReady && this.hasViewPermission()
    } catch { this.nativeReady = false }
  }

  private hasViewPermission(): boolean {
    return this.manager.checkAccessTokenSync(this.context().applicationInfo.accessTokenId, 'ohos.permission.FLOAT_VIEW') === 0
  }

  private async enableView(): Promise<void> {
    try {
      if (!this.hasViewPermission()) {
        await this.manager.requestPermissionsFromUser(this.context(), ['ohos.permission.FLOAT_VIEW'])
      }
      this.nativeOn = this.hasViewPermission()
      this.nativeNote = this.nativeOn ? '' : '未获得闪控窗权限，识别结果将显示在灵识内。'
    } catch (e) {
      this.nativeNote = '闪控窗授权失败 ' + (e as BusinessError).code
    }
  }

  private async presentView(): Promise<boolean> {
    const c = this.ctrl
    if (!c || !this.result || this.view) return false
    if (!this.nativeReady || !this.nativeOn) {
      this.nativeNote = this.nativeReady ? '请在首页授权闪控窗。' : '当前设备或窗口模式不支持闪控窗。'
      return false
    }
    let stage = '创建'
    let v: floatView.FloatViewController | undefined
    let stoppedBall = false
    try {
      const template = floatView.FloatViewTemplateType.ROUNDED_RECTANGLE
      const view = await floatView.create({ context: this.context(), templateType: template, isConfirmOnClose: true })
      v = view
      this.view = view
      stage = '加载'
      const storage = new LocalStorage()
      const command: CaptureCommand = {
        collapse: () => { this.collapseResult(view) },
        prepareCalendar: () => this.restoreForeground(view)
      }
      storage.setOrCreate('floatCapture', command)
      storage.setOrCreate('scanId',this.previewId)
      storage.setOrCreate('floatSelection', this.selection())
      storage.setOrCreate('floatAnalysis', this.captureAnalysis ?? null)
      await view.setUIContext('pages/FloatResult', storage)
      await view.setWindowSize(floatView.getFloatViewLimits(template).maxSize)

      stage = '切换'
      let confirmStop: () => void = () => {}
      const stopped = new Promise<void>((resolve) => { confirmStop = resolve })
      const watchStop = (state: floatingBall.FloatingBallState): void => {
        if (state === floatingBall.FloatingBallState.STOPPED) confirmStop()
      }
      c.on('stateChange', watchStop)
      try {
        await c.stopFloatingBall()
        stoppedBall = true
        const timer = setTimeout(confirmStop, 1800)
        await stopped
        clearTimeout(timer)
      } finally {
        c.off('stateChange', watchStop)
      }

      stage = '启动'
      let ready = false
      let confirmStart: (shown: boolean) => void = () => {}
      const started = new Promise<boolean>((resolve) => { confirmStart = resolve })
      view.onStateChange((info: floatView.FloatViewStateChangeInfo) => {
        if (this.view !== view) return
        if (info.state === floatView.FloatViewState.STARTED) {
          confirmStart(true)
        } else if (info.state === floatView.FloatViewState.STOPPED || info.state === floatView.FloatViewState.ERROR) {
          confirmStart(false)
          if (ready) {
            this.view = undefined
            const resume = this.restarting || (info.state === floatView.FloatViewState.ERROR &&
              !!AppStorage.get<boolean>('lingForeground'))
            const back = this.backAfterResume
            this.backAfterResume = false
            this.restarting = false
            this.active = false
            if (resume) this.resumeBall(c,back)
          }
        }
      })
      await view.start()
      const timer = setTimeout(() => confirmStart(false), 2500)
      ready = await started
      clearTimeout(timer)
      if (!ready || this.view !== view) throw new Error('未收到启动确认')

      stage = '返回'
      if (this.returnBack) await this.context().moveAbilityToBackground()
      this.returnBack = false
      this.nativeNote = ''
      return true
    } catch (e) {
      if (this.view === v) this.view = undefined
      if (stoppedBall) this.active = false
      if (v) await v.stop().catch(() => {})
      if (stoppedBall) await this.resumeBall(c)
      this.nativeNote = '闪控窗' + stage + '失败 · ' + ((e as BusinessError).code || (e as Error).message)
      return false
    }
  }

  private async resumeBall(c: floatingBall.FloatingBallController, back: boolean = false): Promise<void> {
    if (this.ctrl !== c) return
    try {
      this.status = this.original ? '请框选' : '点击识屏'
      this.pending = true
      await c.startFloatingBall(this.params())
      this.active = true
      if (back) await this.context().moveAbilityToBackground()
    } catch (e) {
      console.warn('LingShi resume failed ' + (e as BusinessError).code)
      this.nativeNote = '请重新开启闪控球 · ' + (e as BusinessError).code
      return
    } finally {
      this.pending = false
    }
  }

  private async collapseResult(v: floatView.FloatViewController): Promise<void> {
    if (this.view !== v || this.restarting || this.taking) return
    const background = !AppStorage.get<boolean>('lingForeground')
    this.restarting = true
    this.backAfterResume = background
    try {
      await this.restoreForeground(v)
      if (this.view !== v) return
      await v.stop()
    } catch (e) {
      this.restarting = false
      this.backAfterResume = false
      this.fail(e as BusinessError)
      this.getUIContext().getPromptAction().showToast({message:'收起失败，请重试'})
    }
  }

  private async restoreForeground(v: floatView.FloatViewController): Promise<void> {
    if (AppStorage.get<boolean>('lingForeground')) return
    await v.restoreMainWindow()
    for (let attempt = 0; attempt < 20; attempt++) {
      if (AppStorage.get<boolean>('lingForeground')) return
      await new Promise<void>((resolve) => setTimeout(resolve, 50))
    }
    throw new Error('无法恢复主窗口')
  }

  onPageShow(): void {
    if (AppStorage.get<boolean>('showLastScan')) {
      AppStorage.setOrCreate('showLastScan',false)
      this.tab = 0
      this.editing = false
      this.expanded = false
      if (this.records.length) this.openRecord(this.records[0])
    }
    this.refresh()
    try {
      this.nativeReady = deviceInfo.sdkApiVersion >= 26 && floatView.isFloatViewEnabled()
      this.nativeOn = this.nativeReady && this.hasViewPermission()
    } catch {
      this.nativeReady = false
      this.nativeOn = false
    }
  }

  private refresh(): void {
    this.computerFirst = this.optionEnabled(preferComputer)
    this.autoAI = this.optionEnabled(autoAnalyze)
    configured().then((ok:boolean) => { this.hasKey = ok }).catch(() => { this.hasKey = false })
    try {
      this.supported = floatingBall.isFloatingBallEnabled()
      this.allowed = this.manager.checkAccessTokenSync(this.context().applicationInfo.accessTokenId, capturePermission) === 0
      this.granted = this.manager.checkAccessTokenSync(this.context().applicationInfo.accessTokenId, permission) === 0
      if (!this.supported) this.note = '当前设备或窗口模式不支持闪控球，请尝试手机全屏模式。'
    } catch (e) {
      this.fail(e as BusinessError)
    }
  }

  private fail(e: BusinessError): void {
    this.note = '操作失败 ' + e.code + ' · ' + e.message
    console.error('LingShi: ' + this.note)
  }

  private ballIcon?: image.PixelMap

  private async loadBallIcon(): Promise<void> {
    if (this.ballIcon) return
    try {
      const data = await this.context().resourceManager.getMediaContent($r('app.media.icon').id)
      const source = image.createImageSource(data.buffer as ArrayBuffer)
      try {
        this.ballIcon = await source.createPixelMap({ desiredSize: { width: 128, height: 128 } })
      } finally {
        await source.release()
      }
    } catch (e) {
      console.warn('LingShi icon decode failed ' + (e as BusinessError).code)
    }
  }

  private params(): floatingBall.FloatingBallParams {
    if (this.ballIcon) {
      return {
        template: floatingBall.FloatingBallTemplate.EMPHATIC,
        icon: this.ballIcon, title: '灵识', content: this.status
      }
    }
    return {
      template: floatingBall.FloatingBallTemplate.NORMAL,
      title: '灵识',
      content: this.status
    }
  }

  private clearPreview(): void {
    this.partial = false
    this.captureAnalysis = undefined
    const old = this.preview
    this.preview = undefined
    this.result = ''
    this.message = ''
    this.lines = []
    this.boxes = []
    this.showActions = false
    this.picked = []
    this.listMode = false
    if (old && old !== this.readingMap) releaseInput(old)
  }

  @State nativeHealth: OcrHealth = new OcrHealth()
  @State pcHealth: OcrHealth = new OcrHealth()
  @State testingOcr: boolean = false
  @State computerFirst: boolean = false
  @State testedAt: string = ''
  private testVersion: number = 0

  private async testOcr(): Promise<void> {
    if (this.testingOcr || this.reading || this.taking) return
    this.refresh()
    const version = ++this.testVersion
    this.testingOcr = true
    this.nativeHealth = new OcrHealth('检测中…')
    this.pcHealth = new OcrHealth('检测中…')
    try {
      const results = await Promise.all([checkOcr(false),checkOcr(true)])
      if (version !== this.testVersion) return
      this.nativeHealth = results[0]
      this.pcHealth = results[1]
      const now = new Date()
      this.testedAt = String(now.getHours()).padStart(2,'0') + ':' + String(now.getMinutes()).padStart(2,'0')
    } finally {
      if (version === this.testVersion) this.testingOcr = false
    }
  }

  private async readScreen(desktop: boolean = false): Promise<void> {
    const shot = this.preview
    if (!shot || this.reading) return
    this.readingMap = shot
    this.reading = true
    this.message = desktop ? '正在电脑上识别…' : '正在本地识别…'
    this.status = '识别中'
    this.ctrl?.updateFloatingBall(this.params()).catch((e: BusinessError) => console.warn(e.message))
    try {
      const size = (await shot.getImageInfo()).size
      let rows: Region[] = []
      if (desktop) {
        rows = await desktopText(shot)
      } else {
        const data = await recognize(shot)
        for (const block of data.blocks) {
          for (const line of block.lines) {
            let l = size.width, t = size.height, r = 0, b = 0
            for (const pt of line.cornerPoints) {
              l = Math.min(l, pt.x)
              t = Math.min(t, pt.y)
              r = Math.max(r, pt.x)
              b = Math.max(b, pt.y)
            }
            rows.push(new Region(line.value, l/size.width, t/size.height, (r-l)/size.width, (b-t)/size.height))
          }
        }
        if (!rows.some((row: Region) => row.w > 0 && row.h > 0) && data.value.trim()) {
          rows = [new Region(data.value, 0, 0, 1, 1)]
        }
      }
      if (shot !== this.preview) return
      this.ratio = size.width / size.height
      this.lines = rows.filter((row: Region) => row.w > 0 && row.h > 0 && row.value.trim().length > 0)
        .sort((a: Region, b: Region) => a.y - b.y || a.x - b.x)
      this.regroup()
      this.result = this.lines.map((row: Region) => row.value).join('\n')
      if (this.result) {
        if (desktop) this.pcHealth = new OcrHealth('可用')
        else this.nativeHealth = new OcrHealth('可用')
      }
      this.status = this.result ? '已识别 ' + this.result.length + ' 字符' : '未发现文字'
      this.message = this.result ? (this.partial ? '选区 · ' : '全屏 · ') + (desktop ? '电脑 OCR · ' : '鸿蒙 OCR · ') + this.status : (desktop ? '电脑 OCR' : '鸿蒙 OCR') + ' 未发现文字，请放大文字或重新框选。'
    } catch (e) {
      if (shot !== this.preview) return
      const issue = describeOcrError(desktop,e as Error)
      this.status = issue.status
      this.message = (desktop ? '电脑 OCR · ' : '鸿蒙 OCR · ') + issue.status + '。' + issue.help
      if (desktop) this.pcHealth = issue
      else this.nativeHealth = issue
    } finally {
      this.reading = false
      this.readingMap = undefined
      if (shot !== this.preview) releaseInput(shot)
    }
  }

  private regroup(): void {
    const groups: Region[] = []
    let last: Region | undefined = undefined
    for (const row of this.lines) {
      const group = groups[groups.length-1]
      const gap = last ? row.y - last.y - last.h : 0
      // Only merge consecutive lines with similar type size and left edge.
      if (!this.byLine && last && group && gap >= -last.h * 0.12 && gap < last.h * 0.85 &&
        Math.abs(row.x - group.x) < 0.028 && Math.abs(row.h - last.h) < last.h * 0.4) {
        const x = Math.min(group.x, row.x)
        group.w = Math.max(group.x + group.w, row.x + row.w) - x
        group.x = x
        group.h = row.y + row.h - group.y
        group.value += '\n' + row.value
      } else {
        groups.push(new Region(row.value, row.x, row.y, row.w, row.h))
      }
      last = row
    }
    this.boxes = groups
    this.showActions = false
    this.picked = []
  }

  private selectBox(i: number): void {
    this.picked = this.picked.includes(i) ? this.picked.filter((n: number) => n !== i) :
      this.picked.concat([i]).sort((a: number, b: number) => a-b)
  }

  private selection(): string {
    return this.picked.map((i: number) => this.boxes[i].value).join('\n')
  }

  @Builder
  actionsSheet() {
    Scroll() {
      Column({ space: 16 }) {
        QuickActions({ source: this.selection(), recordTime:this.previewId, captureAnalysis: this.captureAnalysis })
        Text(this.selection()).fontColor('#606269').fontSize(15)
      }.width('100%').padding(22)
    }.backgroundColor('#F3F4F6')
  }

  @Builder
  selectionPanel() {
    Row({ space: 6 }) {
      Button(this.byLine ? '改按段选' : '改按行选').fontSize(14).backgroundColor('#E7E8EC').fontColor(graphite)
        .onClick(() => { this.byLine = !this.byLine; this.regroup() })
      Button(this.listMode ? '原图点选' : '列表点选').fontSize(14).backgroundColor('#E7E8EC').fontColor(graphite)
        .onClick(() => { this.listMode = !this.listMode })
      Blank()
      Text(this.picked.length + ' / ' + this.boxes.length).fontColor(graphite)
    }.width('100%')
    Text('点文字框选择，再点取消。切换行与段会重选。').fontSize(13).fontColor('#606269')
    Row({ space: 8 }) {
      Button(this.picked.length ? '复制所选 · ' + this.picked.length : '复制全部文字')
        .layoutWeight(1).backgroundColor(graphite).onClick(() => { this.copyResult(!this.picked.length) })
      Button('快捷操作').enabled(this.picked.length > 0).fontSize(14).backgroundColor('#191A1D')
        .onClick(() => { this.showActions = true })
        .bindSheet($$this.showActions, this.actionsSheet(), { height: SheetSize.LARGE, showClose: true })
      Button('取消选择').fontSize(14).enabled(this.picked.length > 0).backgroundColor('#E7E8EC').fontColor(graphite)
        .onClick(() => { this.picked = [] })
    }.width('100%')
    if (this.listMode) {
      ForEach(this.boxes, (r: Region, i: number) => {
        Text((this.picked.includes(i) ? '✓  ' : '○  ') + r.value).width('100%').padding(12).fontColor(ink)
          .backgroundColor(this.picked.includes(i) ? '#E7E8EC' : Color.White).borderRadius(12)
          .onClick(() => this.selectBox(i))
      }, (r: Region, i: number) => String(this.byLine) + '-' + i)
    } else if (this.preview) {
      Stack({ alignContent: Alignment.TopStart }) {
        Image(this.preview).width('100%').height('100%').objectFit(ImageFit.Fill)
        ForEach(this.boxes, (r: Region, i: number) => {
          Row().width(r.w*100 + '%').height(r.h*100 + '%')
            .position({ x: r.x*100 + '%', y: r.y*100 + '%' })
            .border({ width: 1, color: this.picked.includes(i) ? graphite : '#83868D' })
            .backgroundColor(this.picked.includes(i) ? '#55767880' : '#18FFFFFF')
            .accessibilityText('选区 ' + (i+1)).onClick(() => this.selectBox(i))
        }, (r: Region, i: number) => String(this.byLine) + '-' + i)
      }.width('100%').aspectRatio(this.ratio)
    }
    if (this.picked.length) {
      QuickActions({ source: this.selection(), recordTime:this.previewId, captureAnalysis: this.captureAnalysis })
      Text(this.selection()).width('100%').fontSize(16).fontColor(ink).padding(12)
        .backgroundColor('#E7E8EC').borderRadius(12).copyOption(CopyOptions.LocalDevice)
    } else {
      Text(this.result).width('100%').fontSize(16).fontColor(ink).copyOption(CopyOptions.LocalDevice)
    }
    Button(this.picked.length ? '复制所选文字' : '复制全部文字').width('100%').backgroundColor(graphite).onClick(() => { this.copyResult(!this.picked.length) })
  }

  private async copyResult(all: boolean = false): Promise<void> {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, all ? this.result : this.selection())
      await pasteboard.getSystemPasteboard().setData(data)
      this.getUIContext().getPromptAction().showToast({ message: all ? '已复制全部文字' : '已复制所选文字' })
    } catch (e) {
      this.message = '复制失败，请长按文字选择复制'
    }
  }

  private optionEnabled(key: string): boolean {
    try {
      return recognitionOption(this.context(), key)
    } catch {
      return false
    }
  }

  private prepareResult(): void {
    this.picked = this.boxes.map((row: Region, index: number) => index)
    this.tab = 0
    this.leaveRecord()
    this.previewId = writeRecent(this.context(),this.result)
    if (!this.optionEnabled(autoAnalyze)) return
    const source = this.selection()
    if (source && source.length <= 3000 && this.captureAnalysis?.source !== source) {
      this.captureAnalysis = new CaptureAnalysis(source)
      const ctx = this.context()
      const id = this.previewId
      this.captureAnalysis.answer.then((plan) => { updateRecord(ctx,id,plan) }).catch(() => {})
    }
  }

  private closePopup(): void {
    this.popup = false
    if (this.returnBack) {
      this.returnBack = false
      this.context().moveAbilityToBackground().catch((e: BusinessError) => this.fail(e))
    }
  }

  @Builder
  resultPopup() {
    Column({space:12}) {
      Row() {
        Image($r('app.media.icon')).width(26).height(26).margin({right:8})
        Text('灵识 · 识屏结果').fontSize(20).fontWeight(FontWeight.Bold).fontColor(ink)
        Blank()
        Button(this.returnBack ? '返回原应用' : '关闭').backgroundColor(pale).fontColor(graphite)
          .onClick(() => this.closePopup())
      }.width('100%')
      Scroll(this.popupScroll) {
        Column({space:12}) {
          if (this.nativeNote) { Text(this.nativeNote).fontColor('#606269') }
          Text(this.message).fontSize(14).fontColor(graphite)
          if (!this.reading && !this.taking && !this.result) {
            Text('电脑识别会通过 HDC 将本次图片交给连接的 Windows 电脑处理。')
              .fontSize(15).lineHeight(23).fontColor(ink)
            Button('用电脑识别本张').fontColor(graphite).backgroundColor(pale).onClick(() => { this.retry(true) })
            Button('查看 OCR 环境').fontColor(ink).backgroundColor(pale).onClick(() => {
              this.returnBack = false
              this.popup = false
              this.tab = 1
              this.refresh()
            })
            Button('重试鸿蒙识别').fontColor(graphite).backgroundColor(pale).onClick(() => { this.retry(false) })
          }
          if (this.result && !this.reading) {
            QuickActions({source:this.selection(), recordTime:this.previewId, analysisFirst:true, remember:true, captureAnalysis:this.captureAnalysis})
            Button('复制全文').backgroundColor(graphite).onClick(() => { this.copyResult(true) })
            OcrPreview({content:this.result})
          }
        }.width('100%').padding({ bottom:32 })
      }.layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%').padding({left:18,right:18,top:24}).backgroundColor('#F3F4F6')
  }

  private async retry(desktop: boolean): Promise<void> {
    if (this.reading || this.taking || this.testingOcr || !this.preview) return
    const token = this.session
    await this.readScreen(desktop)
    if (token !== this.session || !this.preview) return
    if (this.result) {
      this.prepareResult()
      if (await this.presentView()) this.popup = false
    }
    if (this.active) this.ctrl?.updateFloatingBall(this.params()).catch((e: BusinessError) => console.warn(e.message))
  }

  private discardShot(): void {
    const shot = this.original
    this.original = undefined
    shot?.release().catch((e: BusinessError) => console.warn(e.message))
  }

  private cancelCrop(): void {
    if (this.taking) return
    this.discardShot()
    this.status = '点击识屏'
    this.ctrl?.updateFloatingBall(this.params()).catch((e: BusinessError) => console.warn(e.message))
    this.closePopup()
  }

  onBackPress(): boolean {
    if (!this.original && this.tab !== 0) {
      this.tab = 0
      return true
    }
    if (!this.original && this.recent.time) {
      this.leaveRecord()
      return true
    }
    if (!this.original) return false
    this.cancelCrop()
    return true
  }

  private async finishCrop(box?: Box): Promise<void> {
    const shot = this.original
    if (!shot || this.taking) return
    this.taking = true
    const token = this.session
    try {
      let target = shot
      if (box) {
        const region: image.Region = { x:box.x, y:box.y, size:{width:box.w,height:box.h} }
        if (deviceInfo.sdkApiVersion >= 22) {
          target = await shot.createCroppedAndScaledPixelMap(region,1,1)
        } else {
          await shot.crop(region)
        }
      }
      if (token !== this.session || !this.original) {
        if (target !== shot) await target.release()
        return
      }
      this.original = undefined
      this.preview = target
      if (target !== shot) shot.release().catch((e: BusinessError) => console.warn(e.message))
      this.partial = !!box
      const computerFirst = this.optionEnabled(preferComputer)
      await this.readScreen(computerFirst)
      if (token !== this.session || !this.preview) return
      if (!this.result && computerFirst) {
        const computerMessage = this.message
        await this.readScreen()
        if (token !== this.session || !this.preview) return
        if (!this.result) this.message = computerMessage + '\n' + this.message
        else this.message = '已切换至鸿蒙 OCR · ' + this.message
      }
      if (this.result) this.prepareResult()
      if (!(await this.presentView())) this.popup = true
    } catch (e) {
      this.cropError = '裁剪失败 ' + (e as BusinessError).code + '，请重新框选'
      this.note = this.cropError
    } finally {
      this.taking = false
      if (this.active) this.ctrl?.updateFloatingBall(this.params()).catch((e: BusinessError) => console.warn(e.message))
    }
  }

  private async capture(c: floatingBall.FloatingBallController): Promise<void> {
    if (this.testingOcr) {
      this.getUIContext().getPromptAction().showToast({message:'正在检测 OCR，请稍后再试'})
      return
    }
    if (this.view || this.original || this.taking || this.reading || this.pending || !this.active) return
    const token = this.session
    this.taking = true
    this.count++
    this.note = ''
    this.clearPreview()
    try {
      const info = await c.getFloatingBallWindowInfo()
      if (token !== this.session) return
      if (info.windowId <= 0) {
        this.status = '窗口不可用'
        this.note = '没有获取到有效的闪控球窗口，已取消截屏。'
      } else {
        const shot = await screenshot.capture({ blackWindowIds: [info.windowId] })
        if (token !== this.session) {
          await shot.release()
          return
        }
        this.cropError = ''
        this.original = shot
        this.status = '请框选'
        this.returnBack = !AppStorage.get<boolean>('lingForeground')
        if (this.returnBack) {
          try {
            await c.restoreMainWindow({ bundleName: this.context().abilityInfo.bundleName, abilityName: 'EntryAbility' })
          } catch (e) {
            this.returnBack = false
            this.note = '自动弹出失败，请回到灵识查看。错误码 ' + (e as BusinessError).code
          }
        }
        if (token !== this.session || !this.original) return
        if (Number(this.getUIContext().getRouter().getLength()) > 1) {
          this.getUIContext().getRouter().back({ url: 'pages/Ball' })
        }
      }
    } catch (e) {
      if (token !== this.session) return
      this.status = '截屏失败'
      this.fail(e as BusinessError)
    } finally {
      this.taking = false
    }
    if (token === this.session) {
      c.updateFloatingBall(this.params()).catch((e: BusinessError) => console.error(e.message))
    }
  }

  private async toggle(): Promise<void> {
    if (this.pending) return
    this.pending = true
    this.note = ''
    try {
      if (this.view) {
        await this.view.stop()
        return
      }
      if (this.active && this.ctrl) {
        await this.ctrl.stopFloatingBall()
        this.active = false
        return
      }
      if (!this.granted) {
        this.refresh()
        if (!this.granted) {
          this.note = '当前安装包未获系统授予闪控球权限，请检查权限声明与调试签名，重新安装后再试。'
          return
        }
      }
      if (deviceInfo.sdkApiVersion < 21) {
        this.note = '手机截屏排除闪控球需要 API 21 或更高版本。'
        return
      }
      if (!this.allowed) {
        const result = await this.manager.requestPermissionsFromUser(this.context(), [capturePermission])
        this.allowed = result.authResults[0] === 0
        if (!this.allowed) {
          this.note = '未获得截屏权限。请在系统设置中检查灵识的截屏权限。'
          return
        }
      }
      if (this.nativeReady && !this.hasViewPermission()) await this.enableView()
      if (!this.ctrl) {
        const controller = await floatingBall.create({ context: this.context() })
        controller.on('stateChange', (state: floatingBall.FloatingBallState) => {
          if (this.view) return
          this.active = state === floatingBall.FloatingBallState.STARTED
          if (!this.active) { this.session++; this.discardShot() }
          console.info('LingShi state ' + state)
        })
        controller.on('click', () => {
          this.capture(controller)
        })
        this.ctrl = controller
      }
      await this.loadBallIcon()
      this.count = 0
      this.status = '点击识屏'
      this.clearPreview()
      await this.ctrl.startFloatingBall(this.params())
      this.active = true
    } catch (e) {
      this.fail(e as BusinessError)
    } finally {
      this.pending = false
    }
  }

  aboutToDisappear(): void {
    this.testVersion++
    const view = this.view
    this.view = undefined
    view?.stop().catch(() => {})
    this.session++
    this.discardShot()
    this.clearPreview()
    const c = this.ctrl
    if (!c) return
    try {
      c.off('click')
      c.off('stateChange')
    } catch (e) { console.error((e as BusinessError).message) }
    if (!view && this.active) c.stopFloatingBall().catch((e: BusinessError) => console.error(e.message))
    this.ctrl = undefined
    this.ballIcon?.release().catch(() => {})
    this.ballIcon = undefined
  }

  @Builder
  line(key: string, value: () => string) {
    Row() {
      Text(key).fontColor('#606269').fontSize(15)
      Blank()
      Text(value()).fontColor(ink).fontWeight(FontWeight.Medium)
    }.width('100%').padding({ top: 12, bottom: 12 })
  }

  build() {
    Stack() {
      if (this.original) {
        CropView({ shot:this.original, busy:this.taking, error:this.cropError,
          cancel:() => this.cancelCrop(), finish:(box?: Box) => { this.finishCrop(box) } })
      } else if (this.taking && this.returnBack && !this.popup) {
        Column({ space: 12 }) {
          LoadingProgress().width(40).height(40).color(graphite)
          Text('正在识别…').fontColor(ink)
        }.justifyContent(FlexAlign.Center).width('100%').height('100%').backgroundColor('#F3F4F6')
      } else {
        Row()
          .width('100%').height('100%')
          .linearGradient({angle:154,colors:[['#E1E3E8',0],['#F7F8FA',0.36],['#EDEEF1',0.76],['#DEE0E5',1]]})
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        this.home()
      }
    }.width('100%').height('100%')
  }

  @Builder
  home() {
    Column() {
      Stack() {
        ForEach([this.tab], (tab: number) => {
          Column() {
            if (tab === 0) {
              if (this.recent.time) {
                this.dashboard()
              } else {
                this.historyPage()
              }
            } else if (tab === 1) {
              this.controls()
            } else {
              this.profile()
            }
          }.width('100%').height('100%')
            .transition(TransitionEffect.asymmetric(
              TransitionEffect.opacity(0.88).animation({ duration: 140, curve: Curve.EaseOut }),
              TransitionEffect.opacity(1)))
        }, (tab: number) => String(tab))
      }.width('100%').layoutWeight(1)
      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width('33.3333%').height(46).borderRadius(23).backgroundColor(ink)
          .translate({ x: (this.tab * 100) + '%' })
          .animation({ duration: 160, curve: Curve.EaseOut })
          .hitTestBehavior(HitTestMode.None)
        Row() {
          this.nav(0,'首页',$r('app.media.ui_house'),$r('app.media.ui_house_active'))
          this.nav(1,'闪控组件',$r('app.media.ui_lens'),$r('app.media.ui_lens_active'))
          this.nav(2,'我的',$r('app.media.ui_user'),$r('app.media.ui_user_active'))
        }.width('100%')
      }.width('92%').constraintSize({ maxWidth: 500 }).padding(4).borderRadius(27)
        .backgroundColor('#B8FFFFFF').backdropBlur(24).border({ width: 1, color: '#F0FFFFFF' })
        .margin({ top: 4, bottom: 8 })
    }.width('100%').height('100%')
      .bindSheet($$this.popup, this.resultPopup(), {height: SheetSize.LARGE, showClose: false, onDisappear: () => { if (!this.popup) this.closePopup() } })
  }

  @Builder
  nav(i:number,label:string,icon:Resource,selected:Resource) {
    Column({space:3}) {
      if (this.tab === i) {
        Image(selected).width(21).height(21)
      } else {
        Image(icon).width(21).height(21)
      }
      Text(label).fontSize(11).fontWeight(FontWeight.Medium).fontColor(this.tab === i ? Color.White : '#575960')
    }.height(46).layoutWeight(1).justifyContent(FlexAlign.Center).borderRadius(23)
      .accessibilitySelected(this.tab === i)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
      .onClick(() => { if (i === 0 && this.tab === 0) this.leaveRecord()
        this.tab = i
        this.refresh() })
  }

  @Builder
  heading(title:string) {
    Row() {
      Text(title).fontSize(30).fontWeight(FontWeight.Bold).fontColor(ink)
      Blank()
      if (this.tab === 0) {
        Text(this.hasKey ? '●  AI 已配置' : '○  本地模式').fontColor(ink).fontSize(12)
          .padding({left:13,right:13,top:7,bottom:7}).backgroundColor('#BFFFFFFF').borderRadius(18)
          .onClick(() => this.openSettings())
      }
    }.width('100%')
  }

  @Builder
  section(label:string) {
    Text(label).fontSize(18).fontWeight(FontWeight.Bold).fontColor(ink).width('100%').margin({top:5})
  }

  private openSettings(): void {
    this.getUIContext().getRouter().pushUrl({url:'pages/Settings'})
  }

  private pictures(pick:boolean = false): void {
    this.getUIContext().getRouter().pushUrl({url:'pages/Index',params:{pick:pick}})
  }

  private stamp(time: number): string {
    const d = new Date(time)
    return (d.getMonth()+1) + '月' + d.getDate() + '日  ' + String(d.getHours()).padStart(2,'0') + ':' + String(d.getMinutes()).padStart(2,'0')
  }

  @State question: string = ''
  @State turns: Turn[] = []
  @State waiting: string = ''
  @State chatError: string = ''
  @State folded: boolean = false
  @State composing: boolean = false
  private chatEpoch: number = 0
  private feed: Scroller = new Scroller()

  private syncHistory(): void {
    if (!this.recent.time) return
    const row = this.records.find((item: Recent) => item.time === this.recent.time)
    if (row) this.recent = row
    else this.leaveRecord()
  }

  private openRecord(row: Recent): void {
    this.resetChat()
    this.recent = row
    this.turns = (row.turns ?? []).slice()
    this.expanded = false
    this.editing = false
    this.feed = new Scroller()
  }

  private leaveRecord(): void {
    this.resetChat()
    this.recent = new Recent()
    this.editing = false
    this.expanded = false
  }

  private resetChat(): void {
    this.chatEpoch++
    this.turns = []
    this.waiting = ''
    this.question = ''
    this.chatError = ''
    this.folded = false
    this.composing = false
  }

  private async submitQuestion(): Promise<void> {
    if (this.waiting || !this.question.trim() || !this.recent.text) return
    if (!this.hasKey) {
      this.openSettings()
      return
    }
    const epoch = ++this.chatEpoch
    const scan = this.recent
    const question = this.question.trim()
    this.waiting = question
    this.question = ''
    this.chatError = ''
    this.folded = false
    this.composing = false
    this.getUIContext().getFocusController().clearFocus()
    this.feed.scrollTo({xOffset:0,yOffset:0})
    try {
      const plan = currentPlan(scan.text,scan.time,scan.plan)
      const snapshot = JSON.stringify(scan.plan)
      const cards = JSON.stringify({cards:plan.drafts,items:plan.items,lastEditedIndex:plan.focusIndex})
      const reply = await askRecent(scan.text,scan.time,scan.plan?.summary ?? '',this.turns,question,cards)
      if (epoch !== this.chatEpoch || scan.time !== this.recent.time) return
      if (JSON.stringify(this.recent.plan) !== snapshot) throw new Error('unclear')
      const result = applyReply(reply,question,plan)
      if (result.update) updateRecord(this.context(),scan.time,plan)
      let answer = result.answer
      if (result.calendar || result.copy) {
        if (this.tab !== 0 || !AppStorage.get<boolean>('lingForeground') || this.original || this.popup) {
          answer += '\n当前不在首页，未执行快捷操作。'
        } else if (result.calendar) {
          try {
            answer += '\n' + await addToCalendar(this.context(),result.calendar.draft,result.calendar.actions,this.getUIContext(),scan.time,true)
          } catch {
            answer += '\n无法打开系统日历，请从卡片重试。'
          }
        } else if (result.copy) {
          try {
            await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN,result.copy.value))
            answer = '已复制' + result.copy.kind + ' · ' + result.copy.value
          } catch {
            answer = '复制失败，请从卡片重试。'
          }
        }
      }
      if (epoch !== this.chatEpoch || scan.time !== this.recent.time) return
      this.turns = this.turns.concat([new Turn(question,answer)])
      updateRecord(this.context(),scan.time,undefined,this.turns)
    } catch (e) {
      if (epoch !== this.chatEpoch) return
      this.question = question
      this.chatError = reason(e as Error)
    } finally {
      if (epoch === this.chatEpoch) this.waiting = ''
    }
  }

  private async copyAnswer(value:string): Promise<void> {
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN,value))
      this.getUIContext().getPromptAction().showToast({message:'回答已复制'})
    } catch {
      this.getUIContext().getPromptAction().showToast({message:'请长按回答复制'})
    }
  }

  private undoEdit(): void {
    if (this.waiting || !this.recent.plan?.previousDrafts) return
    const plan = currentPlan(this.recent.text,this.recent.time,this.recent.plan)
    if (!plan.previousDrafts) return
    plan.drafts = plan.previousDrafts
    plan.previousDrafts = undefined
    plan.focusIndex = -1
    this.turns = this.turns.concat([new Turn('撤销上次卡片修改','卡片已还原。系统日历中的日程未变。')])
    updateRecord(this.context(),this.recent.time,plan,this.turns)
    this.folded = false
    this.feed.scrollTo({xOffset:0,yOffset:0})
  }

  @Builder
  conversation() {
    if (this.turns.length || this.waiting || this.chatError) {
      Row({space:14}) {
        Text('识屏问答').fontSize(18).fontWeight(FontWeight.Bold).fontColor(ink)
        Blank()
        Text(this.folded ? '展开' : '收起').fontSize(14).fontColor(ink).onClick(() => { this.folded = !this.folded })
        Text('清空对话').fontSize(14).fontColor('#606269').onClick(() => {
          this.getUIContext().showAlertDialog({title:'清空本次对话？',message:'最近识别和智能事项将保留。',
            primaryButton:{value:'取消',action:() => {}},secondaryButton:{value:'清空',action:() => {
              this.resetChat()
              updateRecord(this.context(),this.recent.time,undefined,[])
            }}})
        })
      }.width('100%')
      if (!this.folded) {
        if (this.chatError) {
          Text(this.chatError).fontSize(14).fontColor(ink).width('100%')
        }
        if (this.waiting) {
          Column({space:10}) {
            Text(this.waiting).width('100%').fontSize(15).fontColor(ink)
            Row({space:8}) {
              LoadingProgress().width(20).height(20).color(ink)
              Text('正在结合原文回答…').fontSize(14).fontColor('#606269')
            }
          }.padding(16).width('100%').backgroundColor(Color.White).borderRadius(18)
        }
        ForEach(this.turns.slice().reverse(),(turn:Turn) => {
          Column({space:12}) {
            Row() {
              Text(turn.question).fontWeight(FontWeight.Medium).fontColor(ink).fontSize(16).lineHeight(23).layoutWeight(1)
              Button('复制回答').fontSize(12).height(30).fontColor(ink).backgroundColor(pale)
                .margin({left:8}).onClick(() => { this.copyAnswer(turn.answer) })
            }.width('100%')
            Divider().color('#E7E8EC')
            Text(turn.answer).width('100%').fontSize(15).lineHeight(24).fontColor(ink).copyOption(CopyOptions.LocalDevice)
          }.padding(16).width('100%').backgroundColor(Color.White).borderRadius(20)
        },(turn:Turn,i:number) => String(this.turns.length-i) + turn.question)
      }
    }
  }

  @Builder
  historyPage() {
    Column({space:16}) {
      Column({ space: 14 }) {
        this.heading('灵识')
        Row({space:10}) {
          this.shortcut($r('app.media.ui_photo'),'图片识别',0)
          this.shortcut($r('app.media.ui_lens'),this.active ? '管理闪控球' : '开启闪控球',1)
        }.width('100%')
      }.width('100%').padding(14).borderRadius(24)
        .backgroundColor('#99FFFFFF').backdropBlur(20).border({ width: 1, color: '#E6FFFFFF' })
      Row() {
        Text('识别记录').fontWeight(FontWeight.Bold).fontSize(19).fontColor(ink)
        Blank()
        Text('最近 ' + this.records.length + ' / 6').fontSize(13).fontColor('#606269')
      }.width('100%')
      Scroll() {
        Column({space:14}) {
          if (this.failure) { Text('本次更改未能保存到设备').fontSize(13).fontColor(ink) }
          if (this.records.length) {
            ForEach(this.records,(row: Recent) => {
              Column({space:12}) {
                Column({space:9}) {
                  Row({space:10}) {
                    Text(recordTitle(row)).fontWeight(FontWeight.Bold).fontSize(19).fontColor(ink)
                      .maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis}).layoutWeight(1)
                    Image($r('app.media.ui_right')).width(16).height(16).opacity(0.55)
                  }.width('100%')
                  Text(row.plan?.summary || row.text).fontSize(14).lineHeight(21).fontColor('#53555D')
                    .maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis}).width('100%')
                }.width('100%')
                Divider().color('#16000000')
                Row({space:8}) {
                  Text(this.stamp(row.time)).fontSize(12).fontColor('#606269')
                  if (row.turns?.length) {
                    Text('继续问答').fontSize(12).fontColor(ink).backgroundColor(pale).padding(5).borderRadius(9)
                  }
                  Blank()
                  Button('删除').fontSize(13).fontColor('#51535A').height(32).backgroundColor('#EFF0F3')
                    .onClick(() => this.removeRecord(row.time))
                }.width('100%')
              }.padding({top:18,bottom:12,left:18,right:18}).width('100%').borderRadius(22)
                .backgroundColor('#B8FFFFFF').backdropBlur(18).border({width:1,color:Color.White})
                .onClick(() => this.openRecord(row))
            },(row: Recent) => String(row.time) + recordTitle(row) + (row.plan?.summary ?? '') + (row.turns?.length ?? 0))
          } else {
            Column({space:12}) {
              Image($r('app.media.ui_sheets')).width(176).height(134)
              Text('从第一次识屏开始').fontSize(21).fontWeight(FontWeight.Bold).fontColor(ink)
              Text('框选屏幕或导入图片后，最近 6 次识别的\n文字和智能事项会显示在这里。')
                .fontSize(14).lineHeight(22).textAlign(TextAlign.Center).fontColor('#606269')
              Button('体验识别示例').fontSize(15).height(44).padding({left:23,right:23}).backgroundColor(ink)
                .margin({top:8}).onClick(() => this.pictures())
            }.width('100%').padding({top:30,bottom:32}).backgroundColor('#B8FFFFFF').backdropBlur(18)
              .borderRadius(26).border({width:1,color:Color.White})
          }
          if (this.preview && !this.result) {
            Text(this.message).fontColor(ink)
            if (!this.reading) {
              Button('重试系统识别').backgroundColor(ink).onClick(() => { this.retry(false) })
              Button('用本机电脑识别').fontColor(ink).backgroundColor(Color.White).onClick(() => { this.retry(true) })
              Image(this.preview).width('100%').height(280).objectFit(ImageFit.Contain)
              Button('清除截图').backgroundColor(ink).onClick(() => this.clearPreview())
            }
          }
          TodoList()
        }.width('100%').padding({top:4,bottom:14})
      }.layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
    }.padding({top:30,left:20,right:20}).width('100%').height('100%')
  }

  @Builder
  dashboard() {
    Column({space:16}) {
      Row({space:10}) {
        Button('‹ 返回').height(36).fontSize(14).fontColor(ink).backgroundColor(Color.White)
          .onClick(() => this.leaveRecord())
        Text(recordTitle(this.recent)).fontSize(20).fontColor(ink).fontWeight(FontWeight.Bold)
          .maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis}).layoutWeight(1)
      }.width('100%')
      Row({space:11}) {
        Image($r('app.media.ui_spark')).width(22).height(22)
        TextInput({text:this.question,placeholder:!this.recent.text ? '识别后可针对原文提问' : this.turns.length ? '继续追问…' : '提问或修改事项…'})
          .fontSize(15).fontColor(ink).placeholderColor('#61636B').layoutWeight(1).padding(0)
          .backgroundColor(Color.Transparent).enabled(!!this.recent.text && !this.waiting).maxLength(1000)
          .enterKeyType(EnterKeyType.Send).onSubmit(() => { this.submitQuestion() })
          .onFocus(() => { this.composing = true }).onBlur(() => { this.composing = false })
          .onChange((v:string) => { this.question = v; this.chatError = '' })
        if (!this.hasKey && this.recent.text) {
          Button('配置 AI').height(34).fontSize(13).backgroundColor(ink).onClick(() => this.openSettings())
        } else {
          Button(this.waiting ? '…' : '↑').width(36).height(36).fontSize(22).fontColor(Color.White).backgroundColor(ink)
            .accessibilityText('发送问题').enabled(!!this.question.trim() && !this.waiting && !!this.recent.text)
            .onClick(() => { this.submitQuestion() })
        }
      }.height(58).width('100%').padding({left:17,right:17}).borderRadius(23)
        .backgroundColor('#DEFFFFFF').backdropBlur(18)
        .border({width:2,color:Color.White})
        .linearGradient({angle:115,colors:[['#D1D3D9',0],['#FFFFFF',0.21],['#F1F2F4',0.68],['#D5D7DD',1]]})
        .shadow({radius:12,color:'#16000000',offsetY:4})
      if (this.recent.text && (this.composing || this.question)) {
        Column({space:8}) {
          Row({space:7}) {
            ForEach(['总结内容','提取关键信息','翻译成中文'],(label:string) => {
              Button(label).height(32).layoutWeight(1).fontSize(13).fontColor(ink).backgroundColor(Color.White)
                .onClick(() => { this.question = label; this.chatError = '' })
            })
          }.width('100%')
          Text('发送将把原文、卡片、摘要、最近 6 轮对话和问题提交给百炼，可能计费。').fontSize(12).lineHeight(17).fontColor('#55575E')
        }.width('100%')
      }
      Scroll(this.feed) {
        Column({space:14}) {
          this.conversation()
          if (this.failure) { Text('本次记录未能同步到本机存储').fontColor(ink).fontSize(13) }
          if (this.recent.text) {
            Row() {
              Text('识别原文').fontSize(18).fontWeight(FontWeight.Bold).fontColor(ink)
              Blank()
              Text(this.stamp(this.recent.time)).fontSize(12).fontColor('#606269')
            }.width('100%')
            Column({space:12}) {
              Text(this.recent.text).lineHeight(24).fontSize(16).fontColor(ink).maxLines(this.expanded ? 10000 : 4)
                .textOverflow({overflow:TextOverflow.Ellipsis}).copyOption(CopyOptions.LocalDevice).width('100%')
              Divider().color('#19000000')
              Row({space:14}) {
                Text(this.expanded ? '收起原文' : '查看原文').fontSize(14).fontColor(ink).onClick(() => { this.expanded = !this.expanded })
                if (this.preview && this.previewId === this.recent.time && this.result && this.recent.text === this.result) {
                  Text(this.editing ? '结束点选' : '原图点选').fontSize(14).fontColor(ink).onClick(() => { this.editing = !this.editing })
                }
                Blank()
                Text('删除记录').fontSize(14).fontColor('#606269').onClick(() => this.removeRecord(this.recent.time))
              }.width('100%')
            }.width('100%').padding(18).backgroundColor('#BFFFFFFF').backdropBlur(16)
              .borderRadius(21).border({width:1,color:Color.White})
            if (this.editing && this.preview && this.result === this.recent.text) {
              this.selectionPanel()
            } else {
              Row() {
                Text('智能事项').fontSize(18).fontWeight(FontWeight.Bold).fontColor(ink)
                Blank()
                if (this.recent.plan?.previousDrafts) {
                  Button('撤销上次修改').fontSize(13).fontColor(ink).backgroundColor(pale).enabled(!this.waiting)
                    .onClick(() => this.undoEdit())
                }
              }.width('100%')
              QuickActions({source:this.recent.text,recordTime:this.recent.time,remember:true,captureAnalysis:this.recent.time === this.previewId ? this.captureAnalysis : undefined})
            }
          }
        }.width('100%').padding({top:6,bottom:14})
      }.layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
    }.padding({top:30,left:20,right:20}).width('100%').height('100%')
  }

  @Builder
  shortcut(icon:Resource,label:string,i:number) {
    Row({space:7}) {
      Image(icon).width(18).height(18)
      Text(label).fontColor(ink).fontSize(14)
    }.height(43).layoutWeight(1).justifyContent(FlexAlign.Center).backgroundColor('#CBFFFFFF').borderRadius(22)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
      .onClick(() => {
        if (i === 0) this.pictures(true)
        else {
          this.tab = 1
          if (!this.active && !this.pending) this.toggle()
        }
      })
  }

  private removeRecord(id:number): void {
    this.getUIContext().showAlertDialog({title:id ? '删除这条识别记录？' : '清空全部识别记录？',
      message:'原文、智能事项和关联问答将一并删除。已保存的系统日程不受影响。',
      primaryButton:{value:'取消',action:() => {}},secondaryButton:{value:'删除',action:() => {
        if (!id || id === this.recent.time) this.leaveRecord()
        if (!id || id === this.previewId) {
          this.clearPreview()
          this.previewId = 0
        }
        deleteRecord(this.context(),id)
      }}})
  }
  @Builder
  ocrPanel() {
    Column({space:10}) {
      Row() {
        Text('OCR 环境检测').fontSize(17).fontWeight(FontWeight.Bold).fontColor(ink)
        Blank()
        Button(this.testingOcr ? '检测中…' : this.testedAt ? '重新检测' : '开始检测')
          .height(36).fontSize(14).backgroundColor(ink).enabled(!this.testingOcr && !this.reading && !this.taking)
          .onClick(() => { this.testOcr() })
      }.width('100%')
      Text('当前优先使用' + (this.computerFirst ? '电脑 OCR' : '鸿蒙 OCR') +
        (this.testedAt && !this.testingOcr ? '  ·  上次检测 ' + this.testedAt : ''))
        .fontColor('#606269').fontSize(13)
      Column() {
        this.line('鸿蒙 OCR', () => this.nativeHealth.status)
        Divider().color('#ECEDEF')
        this.line('电脑 OCR · HDC', () => this.pcHealth.status)
        Divider().color('#ECEDEF')
        this.line('AI 密钥', () => this.hasKey ? '已配置' : '未配置')
      }.width('100%')
      if (this.nativeHealth.help) {
        Text('鸿蒙端 · ' + this.nativeHealth.help).fontSize(13).lineHeight(20).fontColor('#494B52')
      }
      if (this.pcHealth.help) {
        Text('电脑端 · ' + this.pcHealth.help).fontSize(13).lineHeight(20).fontColor('#494B52')
      }
      if (!this.testingOcr && this.testedAt && this.nativeHealth.status !== '可用' && this.pcHealth.status !== '可用') {
        Button('使用内置示例').height(34).fontSize(14).backgroundColor(pale).fontColor(ink).onClick(() => this.pictures())
      }
      Text('只用内置测试图检测两端，不读取个人截图，不调用 AI。密钥状态仅表示是否保存。')
        .fontSize(12).fontColor('#606269').lineHeight(18)
      Button('调整识别偏好').height(34).fontSize(14).backgroundColor(pale).fontColor(ink)
        .onClick(() => this.openSettings())
    }.alignItems(HorizontalAlign.Start).width('100%').padding(16).borderRadius(20).backgroundColor(Color.White)
  }

  @Builder
  controls() {
    Scroll() {
      Column({space:14}) {
        this.heading('闪控组件')
        Column({space:10}) {
          Stack() {
            Image($r('app.media.ui_orb')).width(140).height(140)
            Image($r('app.media.icon')).width(62).height(62).borderRadius(15)
              .shadow({radius:this.active ? 14 : 7,color:'#45000000',offsetY:4})
          }
          Text(this.pending ? '处理中…' : this.active ? '闪控球已开启' : '闪控球未开启')
            .fontSize(19).fontColor(ink).fontWeight(FontWeight.Bold)
          Text(this.active ? '点球后拖动框选要识别的区域' : '在其他应用中随时截取屏幕文字').fontSize(13).fontColor('#45474D')
          Button(this.active ? '关闭闪控球' : '开启闪控球').backgroundColor(ink).width('82%').height(45).fontSize(16)
            .enabled(!this.pending && !this.taking && !this.reading && (this.active || this.supported))
            .margin({top:6}).clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 }).onClick(() => { this.toggle() })
        }.padding({top:13,bottom:22}).width('100%').borderRadius(26).border({width:1,color:Color.White})
          .linearGradient({angle:127,colors:[['#C3C6CC',0],['#FDFDFE',0.27],['#D8DAE0',0.49],['#EEEFF2',0.75],['#BFC2C8',1]]})
        if (this.note) { Text(this.note).fontColor(ink).fontSize(14) }
        this.ocrPanel()
        this.section('组件偏好')
        Column({space:8}) {
          Row() {
            Text('识屏后自动分析').fontSize(16).fontColor(ink).layoutWeight(1)
            Toggle({type:ToggleType.Switch,isOn:this.autoAI}).selectedColor(ink).enabled(!this.saving)
              .onChange((value:boolean) => { this.setAutomatic(value) })
          }.width('100%')
          Text('开启后将选区文字发送至百炼，可能计费。需要在「我的」配置 API Key。')
            .fontSize(13).lineHeight(20).fontColor('#606269')
        }.width('100%').padding(16).borderRadius(20).backgroundColor(Color.White)
        this.section('基础授权')
        this.permissionsPanel()
        this.section('使用提示')
        ExpandableNote({
          preview: '点球后拖动框选，松手即可识别。受保护的页面可能无法截图。',
          detail: '点球后拖动框选，松手即可识别。受保护的页面可能无法截图。选择「收起留球」可继续使用。点击右上角 × 并确认会结束服务。系统清理后台后，请重新开启闪控球。'
        })
      }.width('100%').padding({top:30,left:20,right:20,bottom:14})
    }.height('100%').align(Alignment.Top).scrollBar(BarState.Off)
  }

  private async setAutomatic(value:boolean): Promise<void> {
    this.saving = true
    this.autoAI = value
    try { await saveRecognitionOption(this.context(),autoAnalyze,value) }
    catch { this.autoAI = !value; this.note = '设置未保存，请重试' }
    finally { this.saving = false }
  }

  @Builder
  permissionsPanel() {
    Column() {
      this.line('闪控球', () => this.supported ? (this.granted ? '已授权' : '未授权') : '设备不支持')
      Divider().color('#ECEDEF')
      Row() {
        Text('屏幕截图').fontSize(15).fontColor(ink).layoutWeight(1)
        if (this.allowed) { Text('已授权').fontColor(ink).fontSize(16) }
        else {
          Button('去授权').fontSize(14).backgroundColor(ink).onClick(async () => {
            try { await this.manager.requestPermissionsFromUser(this.context(),[capturePermission]); this.refresh() }
            catch { this.note = '请在系统设置中检查截屏权限' }
          })
        }
      }.height(48).width('100%')
      Divider().color('#ECEDEF')
      Row() {
        Text('原生闪控窗').fontSize(15).fontColor(ink).layoutWeight(1)
        if (!this.nativeReady || this.nativeOn) {
          Text(this.nativeOn ? '已授权' : '设备不支持').fontSize(16).fontColor(ink)
        } else {
          Button('去授权').backgroundColor(ink).fontSize(14).onClick(() => { this.enableView() })
        }
      }.height(48).width('100%')
      if (this.nativeNote) { Text(this.nativeNote).fontSize(13).fontColor('#606269') }
    }.padding({left:18,right:18,top:6,bottom:6}).width('100%').backgroundColor(Color.White).borderRadius(20)
  }

  @Builder
  setting(icon:Resource,title:string,id:number) {
    Row({space:13}) {
      Image(icon).height(21).width(21)
      Text(title).fontSize(16).fontColor(ink).layoutWeight(1)
      if (id === 0) { Text('Qwen Plus').fontColor('#64666C').fontSize(13) }
      Image($r('app.media.ui_right')).height(16).width(16).opacity(0.6)
        .rotate({angle:this.detail === id ? 90 : 0})
    }.height(58).width('100%').onClick(() => {
      if (id === 0) this.openSettings()
      else if (id === 3) this.pictures()
      else this.detail = this.detail === id ? -1 : id
    })
  }

  @Builder
  profile() {
    Scroll() {
      Column({space:15}) {
        this.heading('我的')
        Stack({alignContent:Alignment.Start}) {
          Row() {
            Blank()
            Image($r('app.media.icon')).width(88).height(88).borderRadius(21).margin({right:24})
              .shadow({radius:15,color:'#35000000',offsetY:7})
          }.width('100%')
          Column({space:7}) {
            Text('灵识').fontWeight(FontWeight.Bold).fontSize(26).fontColor(ink)
            Text('智能识屏助手').fontSize(14).fontColor('#4B4D54')
            Text(this.hasKey ? '●  AI 已配置' : '○  本地模式').fontSize(12).fontColor(ink)
              .backgroundColor('#BFFFFFFF').padding({left:12,right:12,top:6,bottom:6}).borderRadius(16).margin({top:10})
          }.alignItems(HorizontalAlign.Start).padding(22)
        }.width('100%').height(158).borderRadius(24).clip(true).border({width:1,color:Color.White})
          .linearGradient({angle:128,colors:[['#BCBFC6',0],['#FFFFFF',0.34],['#CACDD4',0.71],['#FAFBFD',1]]})
        this.section('智能服务')
        Column() {
          this.setting($r('app.media.ui_spark'),'AI 服务与识别偏好',0)
        }.width('100%').padding({left:17,right:17}).borderRadius(20).backgroundColor(Color.White)
        this.section('通用')
        Column() {
          this.setting($r('app.media.ui_shield'),'权限管理',1)
          if (this.detail === 1) {
            this.permissionsPanel()
            Text('截屏用于获取选区，闪控窗用于在其他应用上方展示结果。撤销授权请前往系统设置。').fontSize(13).lineHeight(21).fontColor('#606269').margin({bottom:12})
          }
          Divider().color('#ECEDEF')
          this.setting($r('app.media.ui_lock'),'隐私与数据',2)
          if (this.detail === 2) {
            Text('本机保留最近 6 条识别记录，每条包含原文、智能事项和最近 6 轮问答。超过上限会移除最早的记录。截图不写入相册。手动保存的摘录可在本地记录中单独移除。')
              .fontSize(14).lineHeight(22).fontColor('#606269')
            Button('清空识别记录').enabled(this.records.length > 0).fontSize(14).backgroundColor(ink).margin(12).onClick(() => this.removeRecord(0))
          }
          Divider().color('#ECEDEF')
          this.setting($r('app.media.ui_file'),'图片识别与本地记录',3)
        }.width('100%').padding({left:17,right:17}).borderRadius(20).backgroundColor(Color.White)
      }.width('100%').padding({top:30,left:20,right:20,bottom:14})
    }.height('100%').align(Alignment.Top).scrollBar(BarState.Off)
  }
}
