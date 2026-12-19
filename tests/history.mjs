import assert from 'node:assert/strict'
import {stripTypeScriptTypes} from 'node:module'
import {readFileSync} from 'node:fs'
const source = ['Rules','Recent'].map(n => readFileSync(new URL('../entry/src/main/ets/'+n+'.ets',import.meta.url),'utf8').replace(/^import .*$/gm,'')).join('\n')
const files = new Map([['/last-scan.json',JSON.stringify({time:15,text:'明天下午打篮球'})]])
const state = new Map()
globalThis.AppStorage={get:k=>state.get(k),setOrCreate:(k,v)=>state.set(k,v)}
globalThis.fs={readTextSync:p=>files.get(p),OpenMode:{},accessSync:p=>files.has(p),unlinkSync:p=>files.delete(p),openSync:p=>({fd:p}),writeSync:(p,v)=>files.set(p,v),closeSync:()=>{},renameSync:(p,q)=>{files.set(q,files.get(p));files.delete(p)}}
const {loadHistory,readRecent,writeRecent,updateRecord,recordTitle,deleteRecord}=await import('data:text/javascript,'+encodeURIComponent(stripTypeScriptTypes(source)))
const ctx={filesDir:''}
assert.equal(recordTitle(loadHistory(ctx)[0]),'打篮球')
const ids=Array.from({length:7},()=>writeRecent(ctx,'明天下午去图书馆复习'))
assert.deepEqual(loadHistory(ctx).map(r=>r.time),ids.slice(1).reverse())
const plan={drafts:[{title:'取快递'},{title:'图书馆期末复习'}]}
updateRecord(ctx,ids[2],plan,Array.from({length:7},(_,i)=>({question:String(i),answer:'答'})))
assert.equal(recordTitle(readRecent(ctx,ids[2])),'图书馆期末复习')
assert.equal(loadHistory(ctx)[4].turns.length,6)
assert.equal(readRecent(ctx).turns.length,0)
assert.equal(recordTitle(readRecent(ctx)),'图书馆复习')
deleteRecord(ctx,ids[2])
updateRecord(ctx,ids[2],plan)
assert.equal(loadHistory(ctx).length,5)
assert.equal(readRecent(ctx,ids[2]).text,'')
const photo=writeRecent(ctx,'整张照片')
writeRecent(ctx,'取件码是3915',photo)
assert.equal(recordTitle(readRecent(ctx)),'取快递')
assert.equal(loadHistory(ctx).length,6)
deleteRecord(ctx,0)
assert.deepEqual(loadHistory(ctx),[])
console.log('History migration, limit, title, independent chats, deletion and late writes passed')
