import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'

export const preferComputer = 'preferComputer'
export const autoAnalyze = 'autoAnalyze'

function settings(context: common.Context): preferences.Preferences {
  return preferences.getPreferencesSync(context, { name: 'recognitionSettings' })
}

export function recognitionOption(context: common.Context, key: string): boolean {
  return settings(context).getSync(key, false) === true
}

export async function saveRecognitionOption(context: common.Context, key: string, enabled: boolean): Promise<void> {
  const store = settings(context)
  const previous = store.getSync(key, false)
  store.putSync(key, enabled)
  try {
    await store.flush()
  } catch {
    store.putSync(key, previous)
    throw new Error("Unable to save recognition settings")
  }
}
