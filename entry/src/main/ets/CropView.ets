import { image } from '@kit.ImageKit'
import { Box, pixels } from './Geometry'

@Component
export struct CropView {
  shot: image.PixelMap | undefined = undefined
  @Prop busy: boolean
  @Prop error: string
  finish: (box?: Box) => void = () => {}
  cancel: () => void = () => {}
  @State widthVp: number = 0
  @State heightVp: number = 0
  @State dragging: boolean = false
  @State rect: Box = new Box(0,0,0,0)
  @State hint: string = '拖动框选文字，松手识别'
  private startX: number = 0
  private startY: number = 0

  private async touch(e: TouchEvent): Promise<void> {
    if (this.busy || !this.shot) return
    if (e.type === TouchType.Cancel || e.touches.length > 1) {
      this.dragging = false
      return
    }
    const point = e.changedTouches[0] || e.touches[0]
    if (!point) return
    const x = Math.min(this.widthVp, Math.max(0,point.x))
    const y = Math.min(this.heightVp, Math.max(0,point.y))
    if (e.type === TouchType.Down) {
      this.startX = x
      this.startY = y
      this.dragging = true
    }
    if (!this.dragging) return
    this.rect = new Box(Math.min(x,this.startX), Math.min(y,this.startY), Math.abs(x-this.startX), Math.abs(y-this.startY))
    if (e.type === TouchType.Up) {
      this.dragging = false
      const rect = this.rect
      try {
        const size = (await this.shot.getImageInfo()).size
        const box = pixels(rect, this.widthVp, this.heightVp, size.width, size.height)
        if (box) this.finish(box)
        else this.hint = '选区太小，请重新拖动'
      } catch {
        this.hint = '无法读取截图尺寸，请重新截屏'
      }
    }
  }

  @Builder
  shade(x: number, y: number, w: number, h: number) {
    Row().position({x:x,y:y}).width(w).height(h).backgroundColor('#92041218').hitTestBehavior(HitTestMode.None)
  }

  build() {
    Column() {
      Stack({alignContent:Alignment.TopStart}) {
        if (this.shot) { Image(this.shot).width('100%').height('100%').objectFit(ImageFit.Contain) }
        if (this.dragging) {
          this.shade(0,0,this.widthVp,this.rect.y)
          this.shade(0,this.rect.y,this.rect.x,this.rect.h)
          this.shade(this.rect.x+this.rect.w,this.rect.y,this.widthVp-this.rect.x-this.rect.w,this.rect.h)
          this.shade(0,this.rect.y+this.rect.h,this.widthVp,this.heightVp-this.rect.y-this.rect.h)
          Row().position({x:this.rect.x,y:this.rect.y}).width(this.rect.w).height(this.rect.h)
            .border({width:2,color:'#59F4BE'}).hitTestBehavior(HitTestMode.None)
        }
        Row().width('100%').height('100%').onTouch((e: TouchEvent) => { this.touch(e) })
      }.width('100%').layoutWeight(1)
        .onAreaChange((old: Area, area: Area) => {
          this.widthVp = Number(area.width)
          this.heightVp = Number(area.height)
          this.dragging = false
        })
      Row({space:8}) {
        Button('取消').fontSize(14).fontColor(Color.White).backgroundColor('#304942').onClick(this.cancel)
        Text(this.busy ? '裁剪中…' : this.error || this.hint).fontSize(13).fontColor(Color.White)
          .textAlign(TextAlign.Center).layoutWeight(1)
        Button('全屏识别').fontSize(14).backgroundColor('#ABF2CE').fontColor('#103F33').onClick(() => this.finish())
      }.enabled(!this.busy).width('100%').padding({left:12,right:12,top:10,bottom:32})
    }.width('100%').height('100%').backgroundColor('#0A1D19').padding({top:32})
  }
}

