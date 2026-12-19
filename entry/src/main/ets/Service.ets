import { Turn, followUp } from './Conversation'
import { asset } from '@kit.AssetStoreKit'
import { util } from '@kit.ArkTS'
import { http } from '@kit.NetworkKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { agent, Message, Plan } from './Agent'

function identity(): asset.AssetMap {
  const map: asset.AssetMap = new Map()
  map.set(asset.Tag.ALIAS, new util.TextEncoder().encodeInto('lingshi.bailian.beijing.v1'))
  return map
}

async function readKey(): Promise<string> {
  const map = identity()
  map.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL)
  try {
    const rows = await asset.query(map)
    if (!rows.length) return ''
    return util.TextDecoder.create('utf-8').decodeToString(rows[0].get(asset.Tag.SECRET) as Uint8Array)
  } catch (e) {
    if ((e as BusinessError).code === 24000002) return ''
    throw new Error('store')
  }
}

export async function configured(): Promise<boolean> {
  return (await readKey()).length > 0
}

export async function saveKey(value: string): Promise<void> {
  const map = identity()
  map.set(asset.Tag.SECRET, new util.TextEncoder().encodeInto(value))
  map.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE)
  await asset.add(map)
}

export async function removeKey(): Promise<void> {
  await asset.remove(identity())
}

interface Choice { message: Message }
interface Reply { choices: Choice[] }

async function send(key: string, body: string): Promise<Message> {
  const client = http.createHttp()
  try {
    const response = await client.request('https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions', {
      method: http.RequestMethod.POST, connectTimeout: 8000, readTimeout: 30000,
      header: { 'Content-Type': 'application/json', 'Authorization': 'Bearer ' + key },
      extraData: body, expectDataType: http.HttpDataType.STRING
    })
    if (response.responseCode !== 200) throw new Error(String(response.responseCode))
    const reply = JSON.parse(response.result as string) as Reply
    return reply.choices[0].message
  } finally {
    client.destroy()
  }
}

export async function analyze(text: string, captured: number = 0): Promise<Plan> {
  const key = await readKey()
  if (!key) throw new Error('missing')
  return agent(text, (body: string) => send(key, body),captured ? new Date(captured) : new Date())
}

export async function askRecent(source: string, captured: number, summary: string, turns: Turn[], question: string, cards: string): Promise<string> {
  const key = await readKey()
  if (!key) throw new Error('missing')
  return followUp(source,captured,summary,turns,question,(body: string) => send(key,body),cards)
}

export async function testKey(input: string): Promise<void> {
  const key = input || await readKey()
  if (!key) throw new Error('missing')
  const messages: Message[] = [{role:'user',content:'回复 OK'}]
  await send(key, JSON.stringify({ model: 'qwen-plus', messages: messages, max_tokens: 8, enable_thinking: false }))
}

export function reason(e: Error): string {
  switch (e.message) {
    case 'target': return '无法唯一确定事项。请在指令中指定第几条，或写出完整的事项名称。'
    case 'dateMismatch': return '识别出的日期与指令不一致，请写明具体日期后重试。'
    case 'unclear': return '没有执行操作。请说明要修改的事项、具体时间和需要执行的动作。'
    case 'long': return '识别内容超过 12000 字或问题超过 1000 字，请缩小选区或精简提问。'
    case 'noAnswer': return '未收到文字回复，请重试。'
    case 'missing': return '尚未配置密钥，请到「我的」里的 AI 服务配置填写。'
    case '401':
    case '403': return '鉴权失败，请核对北京地域的 API Key 和模型权限。'
    case '429': return '服务限流或额度不足，请稍后重试。'
    case 'store': return '无法读取系统安全存储。'
    case 'invalid': return '模型返回的建议无法核实，未执行操作。'
    default: return '请求未完成，请检查网络、账户余额或模型服务。'
  }
}


export class CaptureAnalysis {
  readonly answer: Promise<Plan>

  readonly source: string

  constructor(source: string) {
    this.source = source
    this.answer = analyze(source)
    this.answer.catch(() => {})
  }
}
