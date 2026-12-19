import assert from 'node:assert/strict'
import {stripTypeScriptTypes} from 'node:module'
import {readFileSync} from 'node:fs'
const source = name => readFileSync(new URL('../entry/src/main/ets/'+name+'.ets',import.meta.url),'utf8').replace(/^import .*$/gm,'')
const uiCode=source('ScheduleCard')
const logic=source('Rules')+'\n'+source('Recent')+'\n'+uiCode.slice(uiCode.indexOf('function notes('),uiCode.indexOf('@Component\nexport struct ScheduleCard'))
const {addToCalendar,localDraft,calendarStatus}=await import('data:text/javascript,'+encodeURIComponent(stripTypeScriptTypes(logic)))
const records=[{time:1,text:'测试'}]
const store=new Map([['scanHistory',records]])
globalThis.AppStorage={get:k=>store.get(k),setOrCreate:(k,v)=>store.set(k,v)}
globalThis.fs={OpenMode:{},openSync:()=>({fd:0}),closeSync:()=>{},renameSync:()=>{},writeSync:()=>{}}
let finish,opens=0,dialogs=0
globalThis.calendarManager={EventType:{NORMAL:0},getCalendarManager:()=>({editEvent:()=>new Promise(resolve=>{opens++;finish=resolve})})}
const ui={getPromptAction:()=>({showDialog:async()=>{dialogs++;return {index:0}}})}
const d=localDraft('明天上午9点开会')
const launch=(chat=false)=>addToCalendar({filesDir:''},d,[],ui,1,chat)
const first=launch()
assert.match(await launch(),/请勿重复/)
finish(-1)
assert.match(await first,/未保存/)
assert.equal(calendarStatus(store.get('scanHistory'),1,d),'')
const second=launch()
finish(56)
assert.match(await second,/已保存/)
assert.match(await launch(true),/已添加过/)
assert.equal(dialogs,0)
assert.match(await launch(),/已取消/)
d.clock='11:00'
assert.match(await launch(true),/原日程/)
assert.equal(dialogs,1)
assert.equal(opens,2)
console.log('Calendar locking, cancellation, successful save, duplicate and changed event checks passed')
