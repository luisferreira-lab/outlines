# Outlines — contrato entre módulos

App de barra de menus (macOS 14+, Swift 6 toolchain, só Command Line Tools — **sem XCTest/Swift Testing, sem Xcode**).
Gestos de 1 dedo nas bordas do trackpad: direita = volume, esquerda = brilho da tela,
topo = luz do teclado, base = próxima/anterior música; toque duplo nos 4 cantos = ação configurável.
Textos da interface em **português do Brasil**.

## Layout

```
Package.swift                      (orquestrador — não mexer)
Sources/OutlinesCore/Models.swift    (orquestrador — ler, não mexer)
Sources/OutlinesCore/GestureEngine.swift (orquestrador — ler, não mexer)
Sources/Outlines/main.swift          (orquestrador)
Sources/Outlines/Multitouch.swift    (orquestrador)
Sources/Outlines/SystemControls.swift (orquestrador)
Sources/Outlines/EventTap.swift      (orquestrador)
Sources/Outlines/Controller.swift    (orquestrador)
Sources/Outlines/SettingsStore.swift (executor A)
Sources/Outlines/MenuBar.swift       (executor A)
Sources/Outlines/CornerRunner.swift  (executor A)
Sources/Outlines/HUD.swift           (executor A)
Sources/OutlinesCheck/main.swift     (executor B)
Makefile, Resources/Info.plist     (executor B)
```

## APIs fornecidas pelo orquestrador (pode chamar)

```swift
// SystemControls.swift
enum SystemControls {
    static func adjustVolume(steps: Int) -> Double          // novo nível 0...1
    static func toggleMute() -> Bool                        // true = mudo
    static func adjustScreenBrightness(steps: Int) -> Double?
    static func adjustKeyboardBrightness(steps: Int) -> Double?
    static func postKey(_ keyCode: UInt16, flags: CGEventFlags = [])   // tecla virtual (Carbon kVK_*)
    static func postMediaKey(_ nxKey: Int32)                // NX_KEYTYPE_*: 16 play, 17 next, 18 previous, 7 mute
}

// Controller.swift
@MainActor final class Controller {
    static let shared: Controller
    var accessibilityTrusted: Bool { get }   // permissão de Acessibilidade
    func requestAccessibility()              // abre o prompt do sistema
    var lastDebugLine: String { get }        // última linha de diagnóstico
}
```

## APIs que o executor A precisa fornecer (assinaturas exatas)

```swift
// SettingsStore.swift — dono das configurações
@MainActor final class SettingsStore {
    static let shared: SettingsStore
    var settings: Settings { get set }   // didSet: salva JSON em UserDefaults (chave "settings.v1")
                                         // e posta Notification.Name.outlinesSettingsChanged
}
extension Notification.Name { static let outlinesSettingsChanged: Notification.Name }

// MenuBar.swift
@MainActor final class MenuBar {
    static let shared: MenuBar
    func install()          // cria NSStatusItem (SF Symbol "hand.point.up.left" ou similar)
}

// CornerRunner.swift
enum CornerRunner {
    static func run(_ action: CornerAction)   // executa fora da thread principal quando for processo
}

// HUD.swift — indicador flutuante estilo macOS (aparece ~1 s, some com fade)
@MainActor enum HUD {
    static func show(symbol: String, title: String, level: Double?)   // level nil = sem barra
}
```

## Regras

- Não editar arquivos de outro dono. Se precisar de algo novo do orquestrador, anote em `NOTES-<executor>.md`.
- Nunca executar o binário do app diretamente (`.build/.../Outlines`) — abre instância e pede permissões. Só `swift build` / `make`.
- Compila com `swift build` sem erros (warnings ok). Swift 6 language mode está desligado (tools-version 5.9).
