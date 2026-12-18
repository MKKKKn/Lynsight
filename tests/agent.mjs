import {readFileSync} from 'node:fs'
import {stripTypeScriptTypes} from 'node:module'
import assert from 'node:assert/strict'
const src = name=>readFileSync(new URL('../entry/src/main/ets/'+name+'.ets',import.meta.url),'utf8')
const {agent}=await import('data:text/javascript,'+encodeURIComponent(stripTypeScriptTypes(src('Rules')+'\n'+src('Agent').replace(/^import .*$/m,''))))
let calls=0
const sample='原定明天上午8点，改到后天下午3点。取件码 8-3-6281'
const tool={role:'assistant',content:null,tool_calls:[{id:'test',type:'function',function:{name:'inspect_selection',arguments:'{}'}}]}
const result=await agent(sample,async raw=>{
  const req=JSON.parse(raw)
  if (++calls===1) {
    assert.equal(req.messages[1].content,sample)
    assert.equal(req.tools[0].function.name,'inspect_selection')
    return tool
  }
  const msg=req.messages.at(-1)
  assert.equal(msg.tool_call_id,'test')
  assert.equal(JSON.parse(msg.content).candidates[0].value,'8-3-6281')
  return {content:JSON.stringify({summary:'改期',choices:[0,0,99,-1],events:[{quote:'后天下午3点',title:'改期',date:null,time:'15:00'}, {quote:'下周三10点',title:'虚构'}]})}
})
assert.equal(calls,2)
assert.deepEqual(result.actions.map(a=>a.kind),['取件码'])
assert.equal(result.drafts.length,1)
assert.equal(result.drafts[0].clock,'15:00')
await assert.rejects(agent(sample,async()=>({tool_calls:[{id:'x',function:{name:'delete_all'}}]})))
await assert.rejects(agent(sample,async()=>{throw new Error('offline')}))
await assert.rejects(agent(sample,async()=>({})))
await assert.rejects(agent('a'.repeat(3001),async()=>tool))
console.log('Agent mock tests passed')
const proposal={quote:'元旦看展',title:'参观画展',date:'2027-01-01',time:null}
const novel=await agent('元旦看展，还有空记得还书',async body=>JSON.parse(body).tools?tool:{content:JSON.stringify({
 summary:'两项安排',choices:[],events:[proposal,proposal,{quote:'有空记得还书',title:'还书',date:'2027-02-30',time:'26:01'}]})})
assert.equal(novel.drafts.length,2)
assert.equal(novel.drafts[0].date,'2027-01-01')
assert.equal(novel.drafts[1].date,'')
assert.equal(novel.drafts[1].clock,'')
console.log('Independent AI proposals passed')
