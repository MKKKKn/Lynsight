@Component
export struct OcrPreview {
  @Prop @Watch('reset') content: string
  @State expanded: boolean = false
  @State overflow: boolean = false
  private available: number = 0

  private reset(): void {
    this.expanded = false
    this.measureContent()
  }

  private measureContent(): void {
    if (this.available <= 0) return
    const measure = this.getUIContext().getMeasureUtils()
    const width = this.available + 'vp'
    const short = measure.measureTextSize({textContent:this.content, fontSize:'13fp',
      lineHeight:'20vp', constraintWidth:width, maxLines:3})
    const full = measure.measureTextSize({textContent:this.content, fontSize:'13fp',
      lineHeight:'20vp', constraintWidth:width, maxLines:4})
    this.overflow = Number(full.height) > Number(short.height)
  }

  build() {
    Column({space:6}) {
      Row() {
        Text('识别原文').fontSize(14).fontWeight(FontWeight.Medium).fontColor('#191A1D')
        Blank()
        if (this.overflow || this.expanded) {
          Button(this.expanded ? '收起原文' : '查看更多').height(30).fontSize(13)
            .fontColor('#191A1D').backgroundColor('#E7E8EC')
            .onClick(() => { this.expanded = !this.expanded })
        }
      }.width('100%')
      if (this.expanded) {
        Text(this.content).fontSize(15).lineHeight(23).fontColor('#303137')
          .width('100%').copyOption(CopyOptions.LocalDevice)
      } else {
        Text(this.content).fontSize(13).lineHeight(20).fontColor('#606269')
          .width('100%').maxLines(3).textOverflow({overflow:TextOverflow.Ellipsis})
          .onAreaChange((_old:Area, area:Area) => {
            this.available = Number(area.width)
            this.measureContent()
          })
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(12).borderRadius(16).backgroundColor(Color.White)
  }
}
