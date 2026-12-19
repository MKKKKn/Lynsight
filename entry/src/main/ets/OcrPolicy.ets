export class OcrHealth {
  status: string
  help: string
  constructor(status: string = '未检测', help: string = '') {
    this.status = status
    this.help = help
  }
}

export function ocrProblem(desktop: boolean, code: number, message: string): OcrHealth {
  if (message === 'tooLarge' || message === 'HTTP413') {
    return new OcrHealth('图片过大','请缩小框选范围。电脑 OCR 单边最多 4096 像素，图片不超过 8 MB。')
  }
  if (message === 'timeout' || (desktop && code === 2300028)) {
    return new OcrHealth('检测超时',desktop ? '检查 HDC 调试连接及电脑 OCR 服务，稍后重试。' : '鸿蒙识别未及时返回，请稍后重试或切换电脑 OCR。')
  }
  if (message === 'busy') return new OcrHealth('引擎忙','上一张图片仍在处理，请稍后重试。')
  if (message === 'invalidResponse') return new OcrHealth('响应异常','请确认 18762 端口运行的是灵识电脑 OCR 服务。')
  if (message === 'encode') return new OcrHealth('图片编码失败','请重新截图并缩小选区。')
  if (desktop) {
    if (message.startsWith('HTTP')) return new OcrHealth('服务异常',message + '，请检查电脑端 OCR 窗口的报错。')
    return new OcrHealth('连接失败','连接模拟器后运行 tools/StartOCR.cmd，保持窗口开启，再重新检测。')
  }
  if (code === 801) return new OcrHealth('设备不支持','可在模拟器使用电脑 OCR，或改用识别示例。')
  return new OcrHealth('识别失败','请重试或切换电脑 OCR。' + (code ? '错误码 ' + code : ''))
}

export function probeResult(text: string): OcrHealth {
  if (text.replace(/\s/g,'').includes('8264')) return new OcrHealth('可用')
  return new OcrHealth(text.trim() ? '结果不匹配' : '未识别出文字','测试图未正确读出，请重新检测或切换引擎。')
}

export function validateDesktopImage(width: number, height: number, bytes: number): void {
  if (width > 4096 || height > 4096 || bytes > 8388608) throw new Error('tooLarge')
}

export function validBox(x: number,y: number,w: number,h: number): boolean {
  return Number.isFinite(x) && Number.isFinite(y) && Number.isFinite(w) && Number.isFinite(h) &&
    x >= 0 && y >= 0 && w > 0 && h > 0 && x+w <= 1.001 && y+h <= 1.001
}
