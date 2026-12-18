import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import assert from 'node:assert/strict'
const source = readFileSync(new URL('../entry/src/main/ets/Rules.ets', import.meta.url),'utf8')
const { suggestions, eventNotes } = await import('data:text/javascript,'+encodeURIComponent(stripTypeScriptTypes(source)))
const now = new Date(2026,11,30,10)
const cases = [
 ['取件码 8 一 3 一 6281 。\n下周一上午 8 点开班会',['8-3-6281','2027-01-04 08:00']],
 ['快递到了，取件码 8-3-6281。',['8-3-6281']],
 ['取件码：８９１２３４',['891234']],
 ['快递 138-0000-0000',['13800000000']],
 ['138 0000 0000\n13800000000',['13800000000']],
 ['下周一上午 8 点在教学楼 302 开班会。\n记得带上实验报告。',['2027-01-04 08:00']],
 ['明天下午3点半',['2026-12-31 15:30']],
 ['2027-01-02 08：30',['2027-01-02 08:30']],
 ['https://example.com/a?b=13800000000。',['https://example.com/a?b=13800000000']],
 ['今天下午1点，明天上午9点',['请只选择一个日期和一个具体时间']],
 ['2026年2月30日 14:00',['日期无效，请检查原文']],
 ['有人看到水杯吗',[]],
 ['取件码 8-3-6281\n联系电话 13800000000',['8-3-6281','13800000000']]
]
assert.equal(eventNotes('取件码 8-3-6281。\n下周一开班会。\n带上实验报告。'),'下周一开班会\n带上实验报告')
for(const [text, expected] of cases) assert.deepEqual(suggestions(text,now).map(s=>s.value),expected,text)
console.log(cases.length+' cases passed')


const sample = '还记的几天前我们一起去打篮球吗，那真的\n刺激，两天后的下午 2 点我们继续啊'
const ref = new Date(2026,11,18,22)
const {eventTitle} = await import('data:text/javascript,'+encodeURIComponent(stripTypeScriptTypes(source)))
assert.equal(eventTitle(sample),'打篮球')
for (const text of [sample,'2 天后下午两点','两天后下午二点','后天 14：00']) {
  assert.equal(suggestions(text,ref)[0].value,'2026-12-20 14:00')
}
assert.equal(suggestions('十二天后上午十点半',now)[0].value,'2027-01-11 10:30')
assert.equal(suggestions('三天后下午三点',new Date(2024,1,27))[0].value,'2024-03-01 15:00')
console.log('Relative dates and basketball example passed')
const {schedules, timestamp}=await import('data:text/javascript,'+encodeURIComponent(stripTypeScriptTypes(source)))
for(const [s,day,time,period] of [
 ['两天后打篮球','2026-12-20','',''],
 ['明天下午打篮球','2026-12-19','','下午'],
 ['下午3点开会','','15:00','下午'],
 ['有空记得还书','','',''],
 ['周末一起出去玩','','','']
]){
 const d=schedules(s,ref)[0]
 assert.deepEqual([d.date,d.clock,d.period],[day,time,period])
}
assert.equal(schedules('明天开会，后天下午3点打篮球',ref).length,2)
assert.equal(schedules('明天开会取消',ref).length,0)
assert.ok(isNaN(timestamp('2026-02-29','09:00')))
assert.ok(isNaN(timestamp('2026-02-28','25:00')))
console.log('Schedule drafts passed')
const walk = schedules('最近总被琐事绊着，心情有点沉闷。明天我们去西丽湖边玩玩啊，慢慢沿着湖边散步。',ref)[0]
assert.deepEqual([walk.title, walk.date, walk.clock, walk.place],['西丽湖散步','2026-12-19','','西丽湖'])
