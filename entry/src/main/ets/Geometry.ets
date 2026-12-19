export class Box {
  x: number
  y: number
  w: number
  h: number
  constructor(x: number, y: number, w: number, h: number) {
    this.x = x
    this.y = y
    this.w = w
    this.h = h
  }
}

// ImageFit.Contain centers the bitmap. Exclude letterboxing before converting vp to px.
export function pixels(box: Box, vw: number, vh: number, pw: number, ph: number): Box | undefined {
  if (!(vw > 0 && vh > 0 && pw > 0 && ph > 0)) return undefined
  const scale = Math.min(vw/pw, vh/ph)
  const dx = (vw - pw*scale)/2
  const dy = (vh - ph*scale)/2
  const x = Math.max(0, Math.floor((Math.min(box.x,box.x+box.w)-dx)/scale))
  const y = Math.max(0, Math.floor((Math.min(box.y,box.y+box.h)-dy)/scale))
  const right = Math.min(pw, Math.ceil((Math.max(box.x,box.x+box.w)-dx)/scale))
  const bottom = Math.min(ph, Math.ceil((Math.max(box.y,box.y+box.h)-dy)/scale))
  if ((right-x)*scale < 12 || (bottom-y)*scale < 12) return undefined
  return new Box(x,y,right-x,bottom-y)
}
