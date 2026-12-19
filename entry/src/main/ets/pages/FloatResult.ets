import { CaptureCommand } from '../Scan'
import { CaptureAnalysis } from '../Service'
import { QuickActions } from '../QuickActions'
import { pasteboard } from '@kit.BasicServicesKit'

@Entry({ useSharedStorage: true })
@Component
struct FloatResult {
  @LocalStorageProp('floatSelection') text: string = ''
  @LocalStorageProp('floatAnalysis') captureAnalysis: CaptureAnalysis | null = null
  @State copied: string = '复制'

  private command(): CaptureCommand | undefined {
    return LocalStorage.getShared()?.get<CaptureCommand>('floatCapture')
  }

  build() {
    Column({space:6}) {
      Row() {
        Text('识屏结果').fontSize(14).fontWeight(FontWeight.Bold).fontColor('#164A41')
        Blank()
        Button('继续识屏').fontSize(13).height(30).backgroundColor('#136655').margin({right:6})
          .onClick(() => { this.copied = '复制'; this.command()?.continueCapture() })
        Button(this.copied).fontSize(13).height(30).fontColor('#136655').backgroundColor('#DCEBE5')
          .onClick(async () => {
            try {
              await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN,this.text))
              this.copied = '已复制'
            } catch { this.copied = '重试' }
          })
      }.width('100%')
      Scroll() {
        Column({space:8}) {
          if (this.text) {
            QuickActions({source:this.text, captureAnalysis:this.captureAnalysis ?? undefined, inFloat:true})
            Text(this.text).width('100%').fontSize(14).fontColor('#48655F')
          }
        }.width('100%')
      }.layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%').padding({left:12,right:12,top:32,bottom:12}).backgroundColor('#F3F8F5')
  }
}
