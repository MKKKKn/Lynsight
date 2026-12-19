import { OcrPreview } from '../OcrPreview'
import { CaptureCommand } from '../Scan'
import { CaptureAnalysis } from '../Service'
import { QuickActions } from '../QuickActions'
import { pasteboard } from '@kit.BasicServicesKit'

@Entry({ useSharedStorage: true })
@Component
struct FloatResult {
  @LocalStorageProp('scanId') scanId: number = 0
  @LocalStorageProp('floatSelection') text: string = ''
  @LocalStorageProp('floatAnalysis') captureAnalysis: CaptureAnalysis | null = null
  @State copied: string = '复制'

  private command(): CaptureCommand | undefined {
    return LocalStorage.getShared()?.get<CaptureCommand>('floatCapture')
  }

  build() {
    Column({space:6}) {
      Row() {
        Button('收起留球').fontSize(13).height(30).fontColor('#191A1D').backgroundColor('#E7E8EC')
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => { this.command()?.collapse() })
        Blank()
        Text('识屏结果').fontSize(14).fontWeight(FontWeight.Bold).fontColor('#191A1D')
        Blank()
        Button(this.copied).fontSize(13).height(30).fontColor('#191A1D').backgroundColor('#E7E8EC')
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(async () => {
            try {
              await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN,this.text))
              this.copied = '已复制'
            } catch { this.copied = '重试' }
          })
      }.width('100%')
      Text('收起后可再次点球识屏，右上角 × 结束服务').fontSize(12).fontColor('#606269')
      Scroll() {
        Column({space:8}) {
          if (this.text) {
            QuickActions({source:this.text, recordTime:this.scanId, captureAnalysis:this.captureAnalysis ?? undefined, inFloat:true})
            OcrPreview({content:this.text})
          }
        }.width('100%')
      }.layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%').padding({left:12,right:12,top:32,bottom:12}).backgroundColor('#F3F4F6')
  }
}
