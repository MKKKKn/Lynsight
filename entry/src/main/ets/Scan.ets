import { http } from '@kit.NetworkKit'
import { OcrHealth, ocrProblem, probeResult, validateDesktopImage, validBox } from './OcrPolicy'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { image } from '@kit.ImageKit'
import { fileIo } from '@kit.CoreFileKit'
import { textRecognition } from '@kit.CoreVisionKit'
import { BusinessError } from '@kit.BasicServicesKit'

// A timed-out native request may still own its input. Defer release until it settles.
let nativeInput: image.PixelMap | undefined
let releasePending = false

export function releaseInput(pixels: image.PixelMap): void {
  if (nativeInput === pixels) {
    releasePending = true
    return
  }
  pixels.release().catch((e: BusinessError) => console.warn('OCR release ' + e.code))
}

async function runNative(pixels: image.PixelMap): Promise<textRecognition.TextRecognitionResult> {
  nativeInput = pixels
  try {
    return await textRecognition.recognizeText({pixelMap:pixels})
  } finally {
    try {
      await textRecognition.release()
    } catch (e) {
      console.warn('OCR engine release ' + (e as BusinessError).code)
    } finally {
      nativeInput = undefined
      if (releasePending) {
        releasePending = false
        releaseInput(pixels)
      }
    }
  }
}

export async function recognize(pixels: image.PixelMap, timeout: number = 15000): Promise<textRecognition.TextRecognitionResult> {
  if (nativeInput) throw new Error('busy')
  let timer: number = 0
  const limit = new Promise<textRecognition.TextRecognitionResult>((_resolve,reject) => {
    timer = setTimeout(() => reject(new Error('timeout')), timeout)
  })
  try {
    return await Promise.race([runNative(pixels),limit])
  } finally { clearTimeout(timer) }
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

export async function desktopText(shot: image.PixelMap, probe: boolean = false): Promise<Region[]> {
  const size = (await shot.getImageInfo()).size
  validateDesktopImage(size.width,size.height,0)
  const packer = image.createImagePacker()
  let bytes: ArrayBuffer
  try {
    bytes = await packer.packToData(shot,{format:'image/jpeg',quality:95})
  } catch {
    throw new Error('encode')
  } finally { await packer.release() }
  validateDesktopImage(size.width,size.height,bytes.byteLength)
  const client = http.createHttp()
  try {
    const response = await client.request('http://127.0.0.1:18762/ocr',{
      method:http.RequestMethod.POST, extraData:bytes, connectTimeout:2500, readTimeout:probe ? 5000 : 12000,
      header:{'Content-Type':'image/jpeg'}, expectDataType:http.HttpDataType.STRING, usingCache:false
    })
    if (response.responseCode !== 200) throw new Error('HTTP'+response.responseCode)
    let rows: Region[]
    try { rows = JSON.parse(response.result as string) as Region[] }
    catch { throw new Error('invalidResponse') }
    if (!Array.isArray(rows) || rows.some((r: Region) => !r || typeof r.value !== 'string' ||
      !validBox(r.x,r.y,r.w,r.h))) throw new Error('invalidResponse')
    return rows
  } finally { client.destroy() }
}

export function describeOcrError(desktop: boolean, err: Error): OcrHealth {
  return ocrProblem(desktop,(err as BusinessError).code,err.message || '')
}

export async function checkOcr(desktop: boolean): Promise<OcrHealth> {
  let sample: image.PixelMap | undefined
  try {
    const surface = new OffscreenCanvas(640,192)
    const draw = surface.getContext('2d')
    draw.fillStyle = '#FFFFFF'
    draw.fillRect(0,0,640,192)
    draw.fillStyle = '#000000'
    draw.font = 'bold 86px sans-serif'
    draw.fillText('灵识 8264',50,122)
    sample = draw.getPixelMap(0,0,640,192)
    const text = desktop ? (await desktopText(sample,true)).map((r: Region) => r.value).join('') :
      (await recognize(sample,7000)).value
    return probeResult(text || '')
  } catch (e) {
    if (!sample) return new OcrHealth('测试图生成失败','请重新检测。')
    return describeOcrError(desktop,e as Error)
  } finally { if (sample) releaseInput(sample) }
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
    const data = await recognize(pixels).catch((e: Error) => {
      const issue = describeOcrError(false,e)
      throw new Error('鸿蒙 OCR · ' + issue.status + '。' + issue.help)
    })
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
    if (!regions.length && data.value.trim()) regions.push(new Region(data.value,0,0,1,1))
    return new Scan(uri, w/h, regions)
  } finally {
    if (pixels) releaseInput(pixels)
    source?.release()
    fileIo.closeSync(file)
  }
}

export interface CaptureCommand {
  collapse: () => void
  prepareCalendar: () => Promise<void>
}
