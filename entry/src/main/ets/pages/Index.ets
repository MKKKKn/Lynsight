import { writeRecent } from '../Recent'
import { QuickActions } from '../QuickActions'
import { chooseScreen, Scan, Region } from '../Scan'
import { preferences } from '@kit.ArkData'

const graphite = '#191A1D'
const ink = '#191A1D'
const messages: string[] = ['最近总被琐事绊着，心情有点沉闷。明天我们去西丽湖边玩玩啊，慢慢沿着湖边散步。', '快递到了，取件码 8-3-6281。', '下周一上午 8 点到 9 点半在教学楼 302 开班会，请准时参加。', '记得带上实验报告。', '两天后一起打篮球吧','明天下午去图书馆复习','有空记得还书']
const names: string[] = ['同学', '林同学', '辅导员', '辅导员', '陈同学','李同学','王同学']

@Entry
@Component
struct Index {
  @State screen: Scan = new Scan('', 1, [])
  @State picked: number[] = []
  @State draft: string = ''
  @State saved: string[] = []
  @State notice: string = ''
  @State busy: boolean = false
  private db?: preferences.Preferences

  aboutToAppear(): void {
    try {
      this.db = preferences.getPreferencesSync(this.getUIContext().getHostContext()!, { name: 'notes' })
      this.saved = JSON.parse(this.db.getSync('items', '[]') as string) as string[]
    } catch {
      this.notice = '无法打开本地记录'
    }
  }

  onPageShow(): void {
    const params = this.getUIContext().getRouter().getParams() as Record<string,boolean>
    if (params && params['pick'] && !this.opened) {
      this.opened = true
      this.load()
    }
  }

  private photoId: number = 0
  private opened: boolean = false

  toggle(i: number): void {
    this.notice = ''
    this.picked = this.picked.includes(i) ? this.picked.filter((n: number) => n !== i) :
      this.picked.concat([i]).sort((a: number, b: number) => a-b)
    this.draft = this.picked.map((n: number) => this.screen.uri ? this.screen.regions[n].value : messages[n]).join('\n')
  }

  reset(s: Scan): void {
    this.photoId = 0
    this.screen = s
    this.picked = []
    this.draft = ''
    this.notice = ''
  }

  async load(): Promise<void> {
    this.busy = true
    try {
      const s = await chooseScreen()
      if (s && s.regions.length) {
        this.reset(s)
        AppStorage.setOrCreate('showLastScan',true)
        this.photoId = writeRecent(this.getUIContext().getHostContext()!,s.regions.map((r: Region) => r.value).join('\n'))
      }
      else if (s) this.notice = '未找到文字，请换一张清晰截图'
    } catch (e) {
      const detail = (e as Error).message || ''
      this.notice = detail.startsWith('鸿蒙 OCR') ? detail + ' 可到「闪控组件」检测环境。' : '无法读取图片，请重新选择清晰的截图。'
    } finally {
      this.busy = false
    }
  }

  suggestion(): string {
    const t = this.draft.trim()
    const code = t.match(/\d{1,3}-\d{1,3}-\d{4,6}/)
    if (code && /取件|快递/.test(t) && !t.includes('\n')) return '取件码 · ' + code[0]
    if (/周[一二三四五六日天]|明天|今天|\d+点|\d+:\d+/.test(t)) return '日程待办 · ' + t
    return '摘录 · ' + t
  }

  async persist(items: string[]): Promise<void> {
    if (!this.db) {
      this.notice = '本地存储不可用'
      return
    }
    this.busy = true
    try {
      await this.db.put('items', JSON.stringify(items))
      await this.db.flush()
      this.saved = items
      this.notice = '本地记录已更新'
    } catch {
      this.notice = '保存失败，请重试'
    } finally {
      this.busy = false
    }
  }

  @Builder
  sample() {
    Column({ space: 10 }) {
      Text('班级群聊  ·  模拟截图').fontSize(13).fontColor('#606269')
      ForEach(messages, (msg: string, i: number) => {
        Column({ space: 5 }) {
          Text(names[i] + (this.picked.includes(i) ? '    ✓ 已选' : '')).fontColor(graphite).fontSize(12)
          Text(msg).fontSize(16).fontColor(ink).lineHeight(23)
        }.width('100%').alignItems(HorizontalAlign.Start).padding(12).borderRadius(14)
        .border({ width: 1.5, color: this.picked.includes(i) ? graphite : '#E7E8EC' })
        .backgroundColor(this.picked.includes(i) ? '#E7E8EC' : Color.White).onClick(() => this.toggle(i))
      })
    }.padding(12).backgroundColor('#E7E8EC').borderRadius(20)
  }

  @Builder
  picture() {
    Stack({ alignContent: Alignment.TopStart }) {
      Image(this.screen.uri).width('100%').height('100%').objectFit(ImageFit.Fill)
      ForEach(this.screen.regions, (r: Region, i: number) => {
        Row().width(r.w*100 + '%').height(r.h*100 + '%')
          .position({ x: r.x*100 + '%', y: r.y*100 + '%' })
          .border({ width: 1, color: this.picked.includes(i) ? '#191A1D' : '#83868D' })
          .backgroundColor(this.picked.includes(i) ? '#55767880' : '#18FFFFFF')
          .onClick(() => this.toggle(i))
      })
    }.width('100%').aspectRatio(this.screen.ratio)
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        Row() {
          Button('‹ 返回').fontColor(ink).backgroundColor(Color.White).onClick(() => this.getUIContext().getRouter().back())
          Text('  图片识别').fontSize(23).fontWeight(FontWeight.Bold).fontColor(ink)
          Blank()
          Text('相册与示例').fontSize(12).fontColor(graphite)
        }.width('100%')
        Row({ space: 10 }) {
          Button(this.busy ? '处理中…' : '从相册选截图').layoutWeight(1).backgroundColor(graphite)
            .onClick(() => { this.load() })
          Button('体验示例').backgroundColor('#E7E8EC').fontColor(graphite)
            .onClick(() => this.reset(new Scan('', 1, [])))
        }.width('100%')
        if (this.notice) {
          Text(this.notice).fontColor('#606269').fontSize(14)
        }
        Text('点选需要的文字，可多选。再次点击取消。').fontColor('#606269').fontSize(14)
        if (this.screen.uri) {
          this.picture()
        } else {
          this.sample()
        }
        if (this.picked.length > 0) {
          Text('已选 ' + this.picked.length + ' 处 · 可编辑').fontWeight(FontWeight.Bold).fontColor(ink)
          TextArea({ text: this.draft }).backgroundColor(Color.White).onChange((v: string) => { this.draft = v })
          if (this.draft.trim().length > 0) {
            Button('查看所选内容详情').width('100%').backgroundColor(ink).onClick(() => {
              AppStorage.setOrCreate('showLastScan',true)
              writeRecent(this.getUIContext().getHostContext()!,this.draft.trim(),this.photoId)
              this.getUIContext().getRouter().back()
            })
            QuickActions({ source: this.draft })
            Text(this.suggestion()).fontColor(graphite).fontSize(15)
            Button(this.saved.includes(this.suggestion()) ? '已保存' : '确认保存到本机')
              .width('100%').backgroundColor(graphite).enabled(!this.saved.includes(this.suggestion()))
              .onClick(() => { this.persist([this.suggestion(), ...this.saved]) })
          }
        }
        Text('本地记录  ' + this.saved.length).fontSize(18).fontWeight(FontWeight.Bold).fontColor(ink)
        ForEach(this.saved, (item: string) => {
          Row({ space: 8 }) {
            Text(item).layoutWeight(1).fontColor(ink)
            Button('移除').fontSize(13).fontColor('#606269').backgroundColor('#E7E8EC')
              .onClick(() => { this.persist(this.saved.filter((s: string) => s !== item)) })
          }.width('100%').padding(12).backgroundColor(Color.White).borderRadius(12)
        })
      }.width('100%').padding({ top: 48, bottom: 48, left: 18, right: 18 })
      .alignItems(HorizontalAlign.Start).enabled(!this.busy)
    }.height('100%').backgroundColor('#F3F4F6').align(Alignment.Top)
  }
}
