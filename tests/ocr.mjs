import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import assert from 'node:assert/strict'
const src = name=>readFileSync(new URL('../entry/src/main/ets/'+name+'.ets',import.meta.url),'utf8').replace(/^import .*$/gm,'')
const {ocrProblem,probeResult,validateDesktopImage,validBox,recognize,releaseInput,desktopText} =
  await import('data:text/javascript,'+encodeURIComponent(stripTypeScriptTypes(src('OcrPolicy')+'\n'+src('Scan'))))
assert.equal(probeResult('灵识 82 64').status,'可用')
assert.notEqual(probeResult('').status,'可用')
assert.notEqual(probeResult('826').status,'可用')
assert.equal(ocrProblem(true,2300028,'').status,'检测超时')
assert.equal(ocrProblem(true,2300007,'').status,'连接失败')
assert.equal(ocrProblem(false,801,'').status,'设备不支持')
assert.throws(()=>validateDesktopImage(4097,960,128),/tooLarge/)
assert.throws(()=>validateDesktopImage(900,400,8388609),/tooLarge/)
assert.ok(validBox(0,0,1,1))
assert.ok(!validBox(-1,0,1,1))
let finish, freed=0,closed=0
const pixels={release:async()=>{freed++},getImageInfo:async()=>({size:{width:300,height:100}})}
globalThis.textRecognition={recognizeText:()=>new Promise(resolve=>{finish=resolve}),release:async()=>{}}
await assert.rejects(recognize(pixels,5),/timeout/)
releaseInput(pixels)
assert.equal(freed,0)
await assert.rejects(recognize(pixels,5),/busy/)
finish({value:'8264'})
await new Promise(r=>setTimeout(r,1))
assert.equal(freed,1)
globalThis.image={createImagePacker:()=>({packToData:async()=>new ArrayBuffer(100),release:async()=>{closed++}})}
let response={responseCode:200,result:'not json'}
globalThis.http={RequestMethod:{},HttpDataType:{},createHttp:()=>({destroy:()=>{closed++},request:async()=>response})}
await assert.rejects(desktopText(pixels),/invalidResponse/)
response.result='[{"value":"test","x":1,"y":0,"w":1,"h":1}]'
await assert.rejects(desktopText(pixels),/invalidResponse/)
response.responseCode=413
await assert.rejects(desktopText(pixels),/HTTP413/)
assert.equal(closed,6)
console.log('OCR probe, errors, limits, malformed responses, timeout and resource cleanup passed')
