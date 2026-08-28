/// Tipo de uma instrução de navegação, sem nenhum texto associado.
///
/// O texto exibido ao usuário (ex.: "Vire à direita") é derivado deste tipo
/// na camada de apresentação — nunca decidido aqui (ver
/// docs/prompts/03_camera_hud.md, item 3).
enum NavigationInstructionType {
  start,
  straight,
  turnLeft,
  turnRight,
  arrived,
}
