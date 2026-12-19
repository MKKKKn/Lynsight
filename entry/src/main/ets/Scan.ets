import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { image } from '@kit.ImageKit'
import { fileIo } from '@kit.CoreFileKit'
import { textRecognition } from '@kit.CoreVisionKit'
import { BusinessError } from '@kit.BasicServicesKit'

// PixelMap 由调用方持有，识别结束后仍可用于预览。
let readers = 0
export async function recognize(pixels: image.PixelMap): Promise<textRecognition.TextRecognitionResult> {
  readers++
  try {
    return await textRecognition.recognizeText({ pixelMap: pixels })
  } finally {
    readers--
    if (readers === 0) {
      await textRecognition.release().catch((e: BusinessError) => console.warn('OCR release ' + e.code))
    }
  }
}

export class Region {
  value: string
  x: number
  y: number
  w: number
  h: number
  constructor(value: string, x: number, y: number, w: number, h: number) {
    this.value = value
    this.x = x
    this.y = y
    this.w = w
    this.h = h
  }
}

export class Scan {
  uri: string
  ratio: number
  regions: Region[]
  constructor(uri: string, ratio: number, regions: Region[]) {
    this.uri = uri
    this.ratio = ratio
    this.regions = regions
  }
}

export async function chooseScreen(): Promise<Scan | undefined> {
  const picker = new photoAccessHelper.PhotoViewPicker()
  const result = await picker.select({ MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE, maxSelectNumber: 1 })
  if (!result.photoUris.length) return undefined
  const uri = result.photoUris[0]
  const file = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY)
  let source: image.ImageSource | undefined
  let pixels: image.PixelMap | undefined
  try {
    source = image.createImageSource(file.fd)
    pixels = await source.createPixelMap()
    const info = await pixels.getImageInfo()
    const w = info.size.width
    const h = info.size.height
    const data = await recognize(pixels)
    const regions: Region[] = []
    for (const block of data.blocks) {
      let left = w, top = h, right = 0, bottom = 0
      for (const line of block.lines) {
        for (const pt of line.cornerPoints) {
          left = Math.min(left, pt.x)
          top = Math.min(top, pt.y)
          right = Math.max(right, pt.x)
          bottom = Math.max(bottom, pt.y)
        }
      }
      if (right > left && bottom > top && block.value.trim()) {
        regions.push(new Region(block.value.trim(), left/w, top/h, (right-left)/w, (bottom-top)/h))
      }
    }
    return new Scan(uri, w/h, regions)
  } finally {
    pixels?.release()
    source?.release()
    fileIo.closeSync(file)
  }
}

export interface CaptureCommand {
  continueCapture: () => void
  prepareCalendar: () => Promise<void>
}
