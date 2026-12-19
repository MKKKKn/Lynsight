@Component
export struct ExpandableNote {
  @Prop preview: string
  @Prop detail: string
  @State expanded: boolean = false

  build() {
    Column({ space: 6 }) {
      Text(this.expanded ? this.detail : this.preview)
        .fontSize(13).lineHeight(21).fontColor('#53555D').width('100%')
      Button(this.expanded ? '收起' : '查看更多', { type: ButtonType.Normal })
        .fontSize(13).fontColor('#24262C').backgroundColor(Color.Transparent)
        .padding({ right: 12 }).height(36)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => { this.expanded = !this.expanded })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
