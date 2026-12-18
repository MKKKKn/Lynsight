import { UIAbility } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'

export default class EntryAbility extends UIAbility {
  onForeground(): void { AppStorage.setOrCreate('lingForeground', true) }
  onBackground(): void { AppStorage.setOrCreate('lingForeground', false) }

  onWindowStageCreate(stage: window.WindowStage): void {
    stage.loadContent('pages/Ball')
  }
}

