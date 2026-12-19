import { UIAbility } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'

export default class EntryAbility extends UIAbility {
  onForeground(): void { AppStorage.setOrCreate('lingForeground', true) }
  onBackground(): void { AppStorage.setOrCreate('lingForeground', false) }

  onWindowStageCreate(stage: window.WindowStage): void {
    stage.loadContent('pages/Ball', (error) => {
      if (error.code) return
      const mainWindow = stage.getMainWindowSync()
      mainWindow.setWindowBackgroundColor('#DEE0E5')
      mainWindow.setWindowSystemBarProperties({
        navigationBarColor: '#00000000',
        navigationBarContentColor: '#191A1D'
      }).catch((err: Error) => console.warn('Navigation bar styling: ' + err.message))
    })
  }
}

