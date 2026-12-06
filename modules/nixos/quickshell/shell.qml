//@ pragma UseQApplication
import Quickshell

ShellRoot {
  Bar {
    id: bar
    panelOpen: panel.open
    onPanelRequested: panel.toggle()
  }
  Panel {
    id: panel
    bar: bar
  }
  Dock {}
}
