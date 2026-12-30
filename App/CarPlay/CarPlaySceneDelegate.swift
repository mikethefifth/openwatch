import CarPlay

/// Entry point CarPlay instantiates from the scene manifest
/// (`CPTemplateApplicationSceneSessionRoleApplication`).
@MainActor
final class CarPlaySceneDelegate: NSObject, CPTemplateApplicationSceneDelegate {
  private var controller: CarPlayVoiceController?

  func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController) {
    let controller = CarPlayVoiceController()
    self.controller = controller
    controller.connect(interfaceController)
  }

  func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didDisconnectInterfaceController interfaceController: CPInterfaceController) {
    controller?.disconnect()
    controller = nil
  }
}
