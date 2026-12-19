import {readFileSync} from 'node:fs'
import {stripTypeScriptTypes} from 'node:module'
import assert from 'node:assert/strict'
const src = name=>readFileSync(new URL('../entry/src/main/ets/'+name+'.ets',import.meta.url),'utf8')
const {agent,calendarNotes,pickupCodes,suggestions,groupCards}=await import('data:text/javascript,'+encodeURIComponent(stripTypeScriptTypes(src('Rules')+'\n'+src('Agent').replace(/^import .*$/m,''))))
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

const walk='我们和李同学去大运中心广场走走'
const pickup='出门前别忘了拿快递'
const selection='等到后天午后日头偏斜的时候，'+walk+'。'+pickup+'，取件码是62-174。'
const mixed=await agent(selection,async body=>JSON.parse(body).tools?tool:{content:JSON.stringify({
  summary:'散步和快递',choices:[],events:[
    {title:'与李同学大运中心广场闲逛',quote:walk,date:null,time:null},
    {title:'取快递',quote:pickup,date:null,time:null}
  ]})})
assert.equal(mixed.drafts.length,2)
assert.deepEqual(mixed.drafts[0].codes,[])
assert.doesNotMatch(calendarNotes(mixed.drafts[0]),/62-174/)
assert.deepEqual(mixed.drafts[1].codes,['62-174'])
assert.match(calendarNotes(mixed.drafts[1]),/^取件码：62-174/)
assert.deepEqual(pickupCodes('取 件 码 是 ６２ — １７４'),['62-174'])
assert.deepEqual(pickupCodes('范围 62-174'),[])
console.log('Pickup calendar regression passed')

const message='等大后天傍晚天色柔和的时候，我们和妹妹去海岸城看书喝咖啡。出门记得先取快递，取件码是3915，驿站联系电话\n13672048159。不用赶时间，慢慢挑书闲聊。'
const info=await agent(message,async body=>JSON.parse(body).tools?tool:{content:JSON.stringify({
  summary:'出门和取件',choices:[],facts:['海岸城','虚构订单号'],
  events:[{title:'喝咖啡',quote:'去海岸城看书喝咖啡'},{title:'取快递',quote:'出门记得先取快递'}]
})})
assert.deepEqual(info.facts,['海岸城'])
assert.deepEqual(info.drafts[1].codes,['3915'])
assert.match(calendarNotes(info.drafts[1]),/13672048159/)
assert.doesNotMatch(calendarNotes(info.drafts[0]),/13672048159|3915/)
assert.deepEqual(suggestions(message).filter(x=>x.kind==='手机号').map(x=>x.value),['13672048159'])
assert.deepEqual(suggestions('１３８ ００\n１２ ３４５６，电话139-1234-5678，x@example.com').map(x=>x.value).sort(),['13800123456','13912345678','x@example.com'])
console.log('Multi-information regression passed')

const stationText='快递已送达菜鸟驿站（海岸城店），取件码3915，驿站联系电话\n13672048159，李同学的手机号是13800123456。'
const labels=suggestions(stationText).map(a=>[a.value,a.label])
assert.deepEqual(labels,[['3915','菜鸟驿站（海岸城店）'],['13672048159','驿站'],['13800123456','李同学']])
assert.deepEqual(suggestions('取件码3915，联系电话13672048159').map(a=>a.label),['',''])
assert.equal(suggestions('驿站电话号码：13672048159')[0].label,'驿站')
const delivery=await agent(stationText,async body=>JSON.parse(body).tools?tool:{content:JSON.stringify({
  summary:'取件',choices:[],events:[{quote:'取件码3915',title:'取快递'}],
  associations:[{index:0,name:'虚构驿站',quote:stationText},{index:1,name:'李同学',quote:stationText}]
})})
assert.match(calendarNotes(delivery.drafts[0]),/菜鸟驿站（海岸城店）/)
assert.match(calendarNotes(delivery.drafts[0]),/驿站电话：13672048159/)
assert.doesNotMatch(calendarNotes(delivery.drafts[0]),/李同学|13800123456|虚构/)
console.log('Station and owner association passed')

const cards=groupCards(delivery.drafts,delivery.items,delivery.facts)
assert.equal(cards.tasks.length,1)
assert.deepEqual(cards.tasks[0].actions.map(x=>x.value),['13672048159'])
assert.deepEqual(cards.separate.map(x=>x.label),['李同学'])
const localCards=groupCards([],suggestions(stationText),[])
assert.equal(localCards.tasks[0].draft.place,'菜鸟驿站（海岸城店）')
assert.deepEqual(localCards.tasks[0].draft.codes,['3915'])
assert.equal(localCards.tasks[0].actions[0].label,'驿站')
const ambiguous=groupCards([],suggestions('取件码3915。取件码5888。驿站电话13672048159'),[])
assert.equal(ambiguous.tasks.length,2)
assert.equal(ambiguous.separate[0].value,'13672048159')
const meeting='明天开会，会议链接https://meet.example.com'
const meetingPlan=await agent(meeting,async body=>JSON.parse(body).tools?tool:{content:JSON.stringify({
  summary:'开会',choices:[],events:[{title:'开会',quote:meeting}]
})})
const meetingCards=groupCards(meetingPlan.drafts,meetingPlan.items,[])
assert.equal(meetingCards.tasks[0].actions[0].kind,'网址')
assert.equal(meetingCards.separate.length,0)
console.log('Task card grouping passed')
