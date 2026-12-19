import {readFileSync} from 'node:fs'
import {stripTypeScriptTypes} from 'node:module'
import assert from 'node:assert/strict'
const source=readFileSync(new URL('../entry/src/main/ets/Geometry.ets',import.meta.url),'utf8')
const {Box,pixels}=await import('data:text/javascript,'+encodeURIComponent(stripTypeScriptTypes(source)))
for (const dx of [-1,1]) for (const dy of [-1,1]) {
  const rect=new Box(dx<0?250:100,dy<0?350:150,150*dx,200*dy)
  assert.deepEqual(pixels(rect,400,600,600,1200),new Box(100,300,300,400))
}
assert.deepEqual(pixels(new Box(-10,-20,500,700),400,600,800,400),new Box(0,0,800,400))
assert.equal(pixels(new Box(0,0,300,100),400,600,800,400),undefined)
assert.equal(pixels(new Box(200,300,5,100),400,600,600,1200),undefined)
console.log('7 crop checks passed')
