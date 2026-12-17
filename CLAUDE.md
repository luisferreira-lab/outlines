# Outlines — guia técnico

App de barra de menus para macOS 14+ (Swift, só Command Line Tools, sem Xcode).
Textos da interface em português do Brasil. Contrato entre módulos: `CONTRACT.md`.

## O que o app faz
Gestos de 1 dedo começando nas bordas do trackpad:
- direita = volume (desliza para cima/baixo)
- esquerda = brilho da tela
- topo = luz do teclado
- base = próxima / anterior música (swipe)
- toque duplo nos 4 cantos = ação configurável no menu

## Comandos
- `make check` — **portão de validação obrigatório** (`swift run -c release OutlinesCheck`): 15 casos do GestureEngine. Tem que passar antes de dar algo por pronto.
- `make app` — compila e monta `build/Outlines.app` (assinado com "Bordas Local Signing").
- `make install` — encerra o app em execução e copia para `/Applications/Outlines.app`.
- `make run` — `install` + `open /Applications/Outlines.app`.
- `make clean` — remove `.build` e `build`.

## Estrutura
- `Sources/OutlinesCore/` — lógica pura e testável (`Models.swift`, `GestureEngine.swift`). Sem frameworks de sistema.
- `Sources/Outlines/` — o app: `Multitouch` (captura de contatos), `SystemControls` (volume, brilho, teclas), `EventTap` (segura o cursor), `Controller` (orquestra + log), `SettingsStore`, `MenuBar`, `CornerRunner`, `HUD`.
- `Sources/OutlinesCheck/` — autoverificação (`make check`). Existe porque não há XCTest/Swift Testing sem Xcode.
- `Resources/Info.plist` (e `AppIcon.icns`, opcional).

## Armadilhas
- **APIs privadas** (MultitouchSupport, DisplayServices, CoreBrightness/KeyboardBrightnessClient) são carregadas com `dlopen`/`dlsym`. Não usar stubs de link. Podem quebrar em atualização do macOS.
- **Layout do contato multitouch: 96 bytes**; `id` @16, `state` @20, `x` @32, `y` @36 (Float normalizados, y=1 é o topo). Estados 3/4 = tocando. Verificado no macOS 26.6.
- **Assinatura**: identidade local "Bordas Local Signing" (autoassinada, no login keychain). O designated requirement usa o hash do certificado, então a permissão de Acessibilidade sobrevive a recompilações. Ad-hoc só como fallback do Makefile (sem a identidade local): a Acessibilidade é pedida de novo a cada build.
- **Nunca executar o binário direto** (`.build/.../Outlines`): abre instância e pede permissões. Usar só `make run` ou `open /Applications/Outlines.app`.
- **Acessibilidade** é necessária só para o event tap que segura o cursor durante o gesto. Ao fim do gesto, o cursor volta à posição inicial (warp).
- Não editar arquivos de outro módulo sem checar o contrato em `CONTRACT.md`.

## Diagnóstico
- Log: `~/Library/Logs/Outlines.log` (eventos; `frames recebidos: N` a cada 10 s, quando o valor muda). Rotação em 512 KB.
- Configurações: UserDefaults do domínio `local.luis.outlines`, chave `settings.v1` (JSON).
  Ver: `defaults read local.luis.outlines settings.v1`.

## Fluxo
1. Mudou código → `make check` → `make run`.
2. Testar o gesto físico no trackpad e conferir o log se algo falhar.
3. Atualizar `HANDOVER.md` ao fim de cada marco.

## Menu escondido
Em MacBook com notch e barra cheia o ícone fica atrás do notch. Reabrir o app (Spotlight "Outlines" ou `open /Applications/Outlines.app`) mostra o menu no cursor (`applicationShouldHandleReopen`).

## Abrir ao iniciar
`SMAppService.mainApp` responde `.notFound` para app autoassinado — não usar. O menu cria/remove
`~/Library/LaunchAgents/local.luis.outlines.login.plist` (`open -a /Applications/Outlines.app`, RunAtLoad). Ver `LoginItem.swift`.
Não usar `sfltool dumpbtm` para checar: pede senha de administrador.
