import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import assert from 'node:assert/strict'
const source = ['Rules','Agent','Conversation','CardCommand'].map(name => readFileSync(new URL('../entry/src/main/ets/'+name+'.ets',import.meta.url),'utf8').replace(/^import .*$/gm,'')).join('\n')
const {currentPlan,applyReply,followUp}=await import('data:text/javascript,'+encodeURIComponent(stripTypeScriptTypes(source)))
const original='明天上午九点去海岸城约会。取件码3915，驿站电话13672048159。'
const at=new Date(2026,11,19,12).getTime()
const plan=currentPlan(original,at)
const question='把刚才的约会改到下午三点，然后添加到系统日历中'
const raw=await followUp(original,at,'',[],question,async body=>{
  const req=JSON.parse(body)
  assert.equal(req.response_format.type,'json_object')
  assert.ok(req.messages[1].content.includes('海岸城'))
  return {content:JSON.stringify({answer:'',action:'calendar',index:0,time:'15:00'})}
},JSON.stringify({cards:plan.drafts,items:plan.items}))
const before=structuredClone(plan.drafts[1])
const result=applyReply(raw,question,plan)
assert.ok(result.update)
assert.equal(result.calendar.draft.clock,'15:00')
assert.equal(result.calendar.draft.date,'2026-12-20')
assert.equal(result.calendar.draft.place,plan.drafts[0].place)
assert.deepEqual(structuredClone(plan.drafts[1]),before)
const change=(action,index,extra={})=>JSON.stringify({action,index,answer:'',...extra})
assert.throws(()=>applyReply(raw,'不要改时间',plan))
assert.throws(()=>applyReply(raw,'改到下午三点',plan))
assert.throws(()=>applyReply(change('edit',8,{time:'15:00'}),question,plan))
assert.throws(()=>applyReply(change('edit',0,{time:'25:00'}),question,plan))
assert.throws(()=>applyReply(change('edit',0,{date:'2026-02-30'}),'改成二月三十日',plan))
assert.throws(()=>applyReply(change('edit',1,{time:'15:00'}),question,plan))
assert.equal(applyReply(change('copy',0),'复制取件码',plan).copy.value,'3915')
assert.equal(applyReply(change('calendar',1),'把快递添加到日历',plan).calendar,undefined)
const next=currentPlan(original,at,plan)
assert.equal(applyReply(change('edit',0,{place:'图书馆'}),'地点改到图书馆',next).update,true)
assert.equal(next.drafts[0].clock,'15:00')
assert.equal(next.drafts[0].place,'图书馆')
assert.equal(applyReply(change('calendar',0),'添加到日历',next).calendar.draft.clock,'15:00')
console.log('Card edits, calendar intent, copy and invalid commands passed')
