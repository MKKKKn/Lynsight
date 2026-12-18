import { suggestions } from '../Rules'
import { TodoList } from '../ScheduleCard'
import { QuickActions } from '../QuickActions'
import { floatingBall, screenshot } from '@kit.ArkUI'
import { image } from '@kit.ImageKit'
import { pasteboard } from '@kit.BasicServicesKit'
import { recognize, Region } from '../Scan'
import { http } from '@kit.NetworkKit'
import { deviceInfo } from '@kit.BasicServicesKit'
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'

const permission: Permissions = 'ohos.permission.USE_FLOAT_BALL'
const capturePermission: Permissions = 'ohos.permission.CUSTOM_SCREEN_CAPTURE'
const green = '#136655'
const pale = '#DCEBE5'
const ink = '#183D38'

@Entry
@Component
struct Ball {
  @State popup: boolean = false
  @State autoPC: boolean = false
  private popupScroll: Scroller = new Scroller()
  @State returnBack: boolean = false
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

  aboutToAppear(): void { this.refresh() }
  onPageShow(): void { this.refresh() }

  private refresh(): void {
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

  private params(): floatingBall.FloatingBallParams {
    return {
      template: floatingBall.FloatingBallTemplate.NORMAL,
      title: '灵识',
      content: this.status
    }
  }

  private clearPreview(): void {
    const old = this.preview
    this.preview = undefined
    this.result = ''
    this.message = ''
    this.lines = []
    this.boxes = []
    this.showActions = false
    this.picked = []
    this.listMode = false
    if (old !== this.readingMap) old?.release().catch((e: BusinessError) => console.error(e.message))
  }

  private async desktopText(shot: image.PixelMap): Promise<Region[]> {
    const packer = image.createImagePacker()
    const client = http.createHttp()
    try {
      const bytes = await packer.packToData(shot, { format: 'image/jpeg', quality: 95 })
      const response = await client.request('http://127.0.0.1:18762/ocr', {
        method: http.RequestMethod.POST, extraData: bytes, connectTimeout: 3000, readTimeout: 12000,
        header: { 'Content-Type': 'image/jpeg' }, expectDataType: http.HttpDataType.STRING
      })
      if (response.responseCode !== 200) throw new Error('OCR failed')
      return JSON.parse(response.result as string) as Region[]
    } finally {
      client.destroy()
      await packer.release()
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
        rows = await this.desktopText(shot)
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
      this.status = this.result ? '已识别 ' + this.result.length + ' 字符' : '未发现文字'
      this.message = this.result ? (desktop ? '电脑 OCR · ' : '鸿蒙 OCR · ') + this.status : '未发现文字，请换一个文字清晰的页面。'
    } catch (e) {
      if (shot !== this.preview) return
      const err = e as BusinessError
      this.status = '识别失败'
      this.message = desktop ? '电脑识别失败，请检查 LocalOcr 服务和调试连接。' :
        '系统 OCR 失败（' + err.code + '）。部分模拟器不支持此引擎。'
    } finally {
      this.reading = false
      this.readingMap = undefined
      if (shot !== this.preview) shot.release().catch((e: BusinessError) => console.warn(e.message))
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
        QuickActions({ source: this.selection() })
        Text(this.selection()).fontColor('#48655F').fontSize(15)
      }.width('100%').padding(22)
    }.backgroundColor('#F3F8F5')
  }

  @Builder
  selectionPanel() {
    Row({ space: 6 }) {
      Button(this.byLine ? '改按段选' : '改按行选').fontSize(14).backgroundColor('#DCEBE5').fontColor(green)
        .onClick(() => { this.byLine = !this.byLine; this.regroup() })
      Button(this.listMode ? '原图点选' : '列表点选').fontSize(14).backgroundColor('#DCEBE5').fontColor(green)
        .onClick(() => { this.listMode = !this.listMode })
      Blank()
      Text(this.picked.length + ' / ' + this.boxes.length).fontColor(green)
    }.width('100%')
    Text('点蓝框选择，再点取消。切换行与段会重选。').fontSize(13).fontColor('#48655F')
    Row({ space: 8 }) {
      Button(this.picked.length ? '复制所选 · ' + this.picked.length : '复制全部文字')
        .layoutWeight(1).backgroundColor(green).onClick(() => { this.copyResult(!this.picked.length) })
      Button('快捷操作').enabled(this.picked.length > 0).fontSize(14).backgroundColor('#136655')
        .onClick(() => { this.showActions = true })
        .bindSheet($$this.showActions, this.actionsSheet(), { height: SheetSize.LARGE, showClose: true })
      Button('取消选择').fontSize(14).enabled(this.picked.length > 0).backgroundColor('#DCEBE5').fontColor(green)
        .onClick(() => { this.picked = [] })
    }.width('100%')
    if (this.listMode) {
      ForEach(this.boxes, (r: Region, i: number) => {
        Text((this.picked.includes(i) ? '✓  ' : '○  ') + r.value).width('100%').padding(12).fontColor(ink)
          .backgroundColor(this.picked.includes(i) ? '#C6F9BC' : Color.White).borderRadius(12)
          .onClick(() => this.selectBox(i))
      }, (r: Region, i: number) => String(this.byLine) + '-' + i)
    } else if (this.preview) {
      Stack({ alignContent: Alignment.TopStart }) {
        Image(this.preview).width('100%').height('100%').objectFit(ImageFit.Fill)
        ForEach(this.boxes, (r: Region, i: number) => {
          Row().width(r.w*100 + '%').height(r.h*100 + '%')
            .position({ x: r.x*100 + '%', y: r.y*100 + '%' })
            .border({ width: 1, color: this.picked.includes(i) ? green : '#4381EF' })
            .backgroundColor(this.picked.includes(i) ? '#805EE991' : '#224388F4')
            .accessibilityText('选区 ' + (i+1)).onClick(() => this.selectBox(i))
        }, (r: Region, i: number) => String(this.byLine) + '-' + i)
      }.width('100%').aspectRatio(this.ratio)
    }
    if (this.picked.length) {
      QuickActions({ source: this.selection() })
      Text(this.selection()).width('100%').fontSize(16).fontColor(ink).padding(12)
        .backgroundColor('#DDF4E6').borderRadius(12).copyOption(CopyOptions.LocalDevice)
    } else {
      Text(this.result).width('100%').fontSize(16).fontColor(ink).copyOption(CopyOptions.LocalDevice)
    }
    Button(this.picked.length ? '复制所选文字' : '复制全部文字').width('100%').backgroundColor(green).onClick(() => { this.copyResult(!this.picked.length) })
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

  private chooseTarget(): void {
    const hits: number[] = []
    this.boxes.forEach((r: Region, i: number) => {
      const matches = suggestions(r.value)
      if (matches.some((a) => a.kind !== '待核对' && (a.kind !== '日程' ||
        a.value.includes('-') || /上午|下午|晚上|开会|上课/.test(r.value)))) hits.push(i)
    })
    if (hits.length === 1) this.picked = hits
    else if (!hits.length && this.boxes.length === 1) this.picked = [0]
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
        Text('灵识 · 识屏结果').fontSize(20).fontWeight(FontWeight.Bold).fontColor(ink)
        Blank()
        Button(this.returnBack ? '返回原应用' : '关闭').backgroundColor(pale).fontColor(green)
          .onClick(() => this.closePopup())
      }.width('100%')
      Scroll(this.popupScroll) {
        Column({space:12}) {
          Text(this.message).fontSize(14).fontColor(green)
          if (!this.reading && !this.taking && !this.result) {
            Text('模拟器可通过 HDC 把截图发送给本机 Windows 离线识别。自动模式只持续到关闭闪控球。')
              .fontSize(15).lineHeight(23).fontColor(ink)
            Button('本次开启期间自动用电脑识别').width('100%').backgroundColor(green)
              .onClick(() => { this.autoPC = true; this.retry(true) })
            Button('仅识别本张').fontColor(green).backgroundColor(pale).onClick(() => { this.retry(true) })
            Button('重试鸿蒙识别').fontColor(green).backgroundColor(pale).onClick(() => { this.retry(false) })
          }
          if (this.result && !this.reading) {
            if (this.picked.length) {
              Text(this.selection()).maxLines(3).textOverflow({overflow:TextOverflow.Ellipsis})
                .width('100%').fontSize(15).fontColor(ink)
              QuickActions({source:this.selection()})
              Row({space:8}) {
                Button('复制选中').onClick(() => { this.copyResult() }).backgroundColor(green)
                Button('重新选择').onClick(() => { this.picked=[] }).backgroundColor(pale).fontColor(green)
              }
            }
            Text('点击文字块查看操作，可多选').width('100%').fontSize(14).fontColor(green)
            ForEach(this.boxes,(r: Region,i: number) => {
              Text((this.picked.includes(i) ? '✓  ' : '') + r.value).fontColor(ink).fontSize(16)
                .padding(12).width('100%').borderRadius(12)
                .backgroundColor(this.picked.includes(i) ? '#C6F9BC' : Color.White)
                .onClick(() => { this.selectBox(i); this.popupScroll.scrollEdge(Edge.Top) })
            },(r: Region,i: number) => this.count + '-' + i + r.value)
            Button('复制全部').backgroundColor(green).onClick(() => { this.copyResult(true) })
          }
        }.width('100%').padding({ bottom:32 })
      }.layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%').padding({left:18,right:18,top:24}).backgroundColor('#F3F8F5')
  }

  private async retry(desktop: boolean): Promise<void> {
    await this.readScreen(desktop)
    if (this.result) this.chooseTarget()
    if (this.active) this.ctrl?.updateFloatingBall(this.params()).catch((e: BusinessError) => console.warn(e.message))
  }

  private async capture(c: floatingBall.FloatingBallController): Promise<void> {
    if (this.taking || this.reading || this.pending || !this.active) return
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
        this.preview = shot
        this.message = '正在识别屏幕文字…'
        this.returnBack = !AppStorage.get<boolean>('lingForeground')
        if (this.returnBack) {
          try {
            await c.restoreMainWindow({ bundleName: this.context().abilityInfo.bundleName, abilityName: 'EntryAbility' })
          } catch (e) {
            this.returnBack = false
            this.note = '自动弹出失败，请回到灵识查看。错误码 ' + (e as BusinessError).code
          }
        }
        if (token !== this.session || !this.preview) return
        if (Number(this.getUIContext().getRouter().getLength()) > 1) this.getUIContext().getRouter().back({url:'pages/Ball'})
        this.popup = true
        await this.readScreen()
        if (!this.result && this.autoPC && token === this.session && this.active) await this.readScreen(true)
        if (this.result) this.chooseTarget()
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
      if (!this.ctrl) {
        const controller = await floatingBall.create({ context: this.context() })
        controller.on('stateChange', (state: floatingBall.FloatingBallState) => {
          this.active = state === floatingBall.FloatingBallState.STARTED
          if (!this.active) { this.session++; this.autoPC = false }
          console.info('LingShi state ' + state)
        })
        controller.on('click', () => {
          this.capture(controller)
        })
        this.ctrl = controller
      }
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
    this.session++
    this.clearPreview()
    const c = this.ctrl
    if (!c) return
    try {
      c.off('click')
      c.off('stateChange')
    } catch (e) { console.error((e as BusinessError).message) }
    if (this.active) c.stopFloatingBall().catch((e: BusinessError) => console.error(e.message))
    this.ctrl = undefined
  }

  @Builder
  line(key: string, value: string) {
    Row() {
      Text(key).fontColor('#54716B').fontSize(15)
      Blank()
      Text(value).fontColor(ink).fontWeight(FontWeight.Medium)
    }.width('100%').padding({ top: 12, bottom: 12 })
  }

  build() {
    Scroll() {
      Column({ space: 18 }) {
        Row() {
          Text('灵识').fontWeight(FontWeight.Bold).fontColor(ink).fontSize(30)
          Blank()
          Button('AI 设置').fontSize(14).backgroundColor('#DCEBE5').fontColor(green)
            .onClick(() => { this.getUIContext().getRouter().pushUrl({ url: 'pages/Settings' }) })
        }.width('100%')
        Column({ space: 18 }) {
          Text(this.active ? '●  已开启' : '○  未开启').fontColor('#C6F9BC').fontSize(15)
          Text(this.count + ' 次').fontSize(48).fontColor(Color.White).fontWeight(FontWeight.Bold)
          Text(this.reading ? '正在识别…' : this.taking ? '正在截屏…' : '本次识屏次数').fontColor('#DBEBE7').fontSize(14)
          Button(this.pending ? '处理中…' : this.active ? '关闭闪控球' : '开启闪控球')
            .backgroundColor('#C6F9BC').fontColor(ink).width('100%').height(48)
            .enabled(!this.pending && !this.taking && !this.reading && (this.active || this.supported))
            .onClick(() => { this.toggle() })
        }.padding(26).width('100%').backgroundColor('#104E45').borderRadius(26)
        if (this.active) {
          Row() {
            Text('系统识别失败时自动用电脑').fontSize(14).fontColor(ink)
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.autoPC }).selectedColor(green)
              .onChange((v: boolean) => { this.autoPC = v })
          }.width('100%')
          Text('开启后通过 HDC 将截图交给本机 Windows 离线识别，关闭闪控球即停用。').fontSize(13).fontColor('#48655F')
        }
        if (this.preview) {
          Row() {
            Text('识别结果').fontColor(ink).fontSize(18)
            Blank()
            Button('清除').enabled(!this.reading).backgroundColor('#DCEBE5').fontColor(green).onClick(() => {
              this.clearPreview()
              this.status = '点击识屏'
              if (this.active) this.ctrl?.updateFloatingBall(this.params()).catch((e: BusinessError) => console.warn(e.message))
            })
          }.width('100%')
          Text(this.message).width('100%').fontSize(14).fontColor(green)
          if (this.result) {
            this.selectionPanel()
          } else if (!this.reading) {
            Button('重试系统识别').onClick(() => { this.retry(false) })
            Text('模拟器调试 · 点击下方按钮，将本张截图通过 HDC 发送给本机 Windows 离线识别。').fontSize(14).fontColor(ink)
            Button('用本机电脑识别').backgroundColor(green).onClick(() => { this.retry(true) })
          }
          if (!this.result && this.preview) {
            Image(this.preview).width('100%').height(480).objectFit(ImageFit.Contain)
          }
        }
        Column() {
          this.line('设备支持', this.supported ? '支持' : '不可用')
          Divider().color('#E5EFEB')
          this.line('闪控球权限', this.granted ? '已授权' : '未授权')
          this.line('截屏权限', this.allowed ? '已授权' : '未授权')
        }.backgroundColor(Color.White).padding(16).borderRadius(20)
        if (this.note) {
          Text(this.note).fontColor('#9F4B16').fontSize(15)
        }
        Text('切换到其他应用，点击「灵识」自动识别屏幕文字。结果会自动弹出。只在内存中保留最近一次图文，不写入相册。')
          .fontSize(15).lineHeight(24).fontColor('#48655F')
        TodoList()
        Button('打开原有选图识别示例').type(ButtonType.Normal).backgroundColor(Color.Transparent)
          .fontColor(green).onClick(() => { this.getUIContext().getRouter().pushUrl({ url: 'pages/Index' }) })
      }.width('100%').padding({ top: 52, bottom: 48, left: 22, right: 22 })
    }.height('100%').backgroundColor('#F3F8F5').align(Alignment.Top)
      .bindSheet($$this.popup, this.resultPopup(), {height: SheetSize.LARGE, showClose: false, onDisappear: () => { if (!this.popup) this.closePopup() } })
  }
}





