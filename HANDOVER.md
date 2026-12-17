# Outlines — handover

## Objetivo
App de barra de menus (macOS 14+) com gestos de 1 dedo nas bordas do trackpad:
direita = volume, esquerda = brilho da tela, topo = luz do teclado, base = próxima/anterior música;
toque duplo nos 4 cantos = ação configurável no menu.

## Estado (2026-12-17)
- v1 completa.
- Instalada em `/Applications/Outlines.app`.
- Portão `make check`: 15/15 ok.
- Permissão de Acessibilidade concedida.
- Validação física dos gestos pelo usuário em andamento.

## Decisões tomadas
- App nativo em vez de artifact (precisa de multitouch, event tap e controles de sistema).
- Gesto de 1 dedo começando na borda, para não conflitar com uso normal do trackpad.
- Cantos: **duplo clique físico** (o usuário aperta o trackpad; toque para clicar desligado) via event tap — 1º clique passa normal, 2º é engolido; só em cantos com ação configurada. Toque duplo leve também funciona. Canto = 20% do trackpad (12% era pequeno: o dedo no canto fica em x≈0,02–0,17).
- Fora dos cantos: Toques com botão físico pressionado, palma (tamanho de contato > 2.0) ou logo após digitar (< 0.5 s) são vetados — assim duplo clique real e palma não disparam ações. "Toque para clicar" está desligado no Mac do usuário; se for ligado, um toque duplo no canto também vira clique no cursor.
- Luz do teclado: usar `setBrightness:fadeSpeed:commit:forKeyboard:` (o `setBrightness:forKeyboard:` não persiste). Com luz ambiente forte o macOS suprime a luz do teclado.
  Se for ligado, um toque duplo também gera clique; reavaliar nesse caso.
- Volume via CoreAudio, sem HUD do sistema (o macOS não mostra o HUD para essa via), por isso há um HUD próprio (`HUD.swift`).
- Assinatura com identidade local autoassinada, nunca ad-hoc, para preservar a permissão de Acessibilidade entre builds.
- Autoverificação própria (`OutlinesCheck`) no lugar de XCTest, porque só há Command Line Tools.

## Como retomar
1. `cd <repo> && make check` (deve dar 15/15).
2. Se for mudar código: editar, `make check`, `make run`.
3. Se um gesto falhar no trackpad: ver `~/Library/Logs/Outlines.log`.
4. Ler `CLAUDE.md` (armadilhas: APIs privadas, layout do contato, assinatura) e `CONTRACT.md` (módulos).

## Ideias futuras
- Ajuste fino de sensibilidade dos gestos (limiares em `GestureEngine.swift`).
- Ícone do app (`Resources/AppIcon.icns`, já previsto no Makefile).
- Suporte a Magic Trackpad externo: já incluso, pois `Multitouch` usa `MTDeviceCreateList` e percorre todos os dispositivos. Falta validar fisicamente.

## Renomeação
O app se chamava "Bordas" até 2026-12-17; agora é "Outlines" (bundle id `local.luis.outlines`, `/Applications/Outlines.app`, log `~/Library/Logs/Outlines.log`). A identidade de assinatura continua "Bordas Local Signing" (nome do certificado existente no keychain). O domínio de UserDefaults mudou com o bundle id: configurações antigas ficam em `local.luis.bordas`.
