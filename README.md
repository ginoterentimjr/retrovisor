# Retrovisor

Uma miniatura flutuante que mostra, ao vivo, o que está em **outra tela** do Mac — como um retrovisor.

Com vários monitores ligados, você coloca uma janelinha na Tela 2 e vê nela o que está sendo projetado na Tela 3 (ou na 1), sem virar a cabeça. Pode abrir quantas miniaturas quiser, cada uma mostrando uma tela.

![Ícone](Resources/icon-1024.png)

## Instalar

**Jeito mais fácil:** baixe o [**Retrovisor.pkg**](https://github.com/ginoterentimjr/retrovisor/releases/latest/download/Retrovisor.pkg) e abra. O instalador fecha o app (se estiver aberto), remove a versão antiga, coloca a nova em **Aplicativos** e abre o Retrovisor. Serve para instalar e para **atualizar**.

Como o instalador não é assinado pela Apple, o macOS pode dizer que não consegue verificar o desenvolvedor. Nesse caso: *Ajustes do Sistema › Privacidade e Segurança*, role até o fim e clique em **Abrir Mesmo Assim**.

Também há o [Retrovisor.dmg](https://github.com/ginoterentimjr/retrovisor/releases/latest/download/Retrovisor.dmg) (arrastar para Aplicativos).

Ou, pelo **Terminal**:

```bash
curl -fsSL https://raw.githubusercontent.com/ginoterentimjr/retrovisor/main/install.sh | bash
```

O comando baixa a versão mais recente, coloca o app em **Aplicativos** e abre.
O mesmo comando serve para **atualizar**.


### Permissão (uma vez)

Na primeira vez, o macOS pede permissão para **Gravação de Tela**. Ative o **Retrovisor** em
*Ajustes do Sistema › Privacidade e Segurança › Gravação de Tela* e depois clique em **Reabrir o Retrovisor** (na própria miniatura ou no ícone da barra de menus): o macOS só aplica a permissão quando o app é aberto de novo.

A partir da versão com atualização automática, o app recebe uma **assinatura fixa deste Mac** na primeira vez em que abre. A permissão é pedida uma última vez e continua valendo nas versões seguintes.

### Atualização automática

O Retrovisor procura versões novas a cada 6 horas e prepara tudo em segundo plano. A troca só acontece quando ele não está em uso: com a tela bloqueada, sem miniaturas abertas, ao sair ou ao abrir. No ícone da barra de menus dá para procurar na hora, instalar já ou desligar o *Atualizar sozinho*. O registro fica em `~/Library/Logs/Retrovisor.log`.

Se a permissão aparece ligada mas a miniatura continua pedindo, é a permissão de uma versão anterior: selecione o Retrovisor na lista, remova com **–**, reabra o app e permita de novo.

Requer macOS 13 (Ventura) ou mais recente. Funciona em Macs com Apple Silicon e Intel.

## Como usar

| Ação | Como fazer |
|---|---|
| Escolher qual tela mostrar | Passe o mouse sobre a miniatura e clique no número do monitor no **painel lateral** (o nome aparece ao passar o mouse). Ou **botão direito** › *Tela 1, 2, 3…* |
| Ligar/desligar o modo controle | Botão da **mãozinha** no painel lateral |
| Passar para a próxima tela | **Clique duplo** na miniatura (com o controle desligado) |
| Ir direto para uma tela | Com a miniatura selecionada, tecle **1** a **9** |
| Saber qual monitor é qual | Ícone na barra de menus › **Identificar as telas** (⌘I) |
| Mover / redimensionar | Arraste a miniatura; puxe as bordas |
| Nova miniatura | Ícone na barra de menus › **Nova miniatura** (⌘N) |

No botão direito também estão:

- **Tamanho**: 1/6, 1/4, 1/3 ou metade da tela.
- **Fluidez**: 5, 15, 30 ou 60 quadros por segundo (menos quadros = menos bateria).
- **Opacidade**: 100%, 85%, 70% ou 50%.
- **Sempre na frente**: a miniatura fica por cima das outras janelas.
- **Mostrar o cursor do mouse** na imagem espelhada.
- **Esconder ao compartilhar a tela**: tenta deixar a miniatura de fora quando você compartilha a tela no Teams, Zoom ou Meet (nem todo app respeita).

### Modo controle: clicar pela miniatura

Ligue no botão da **mãozinha** do painel lateral (ou em **botão direito › Controlar a tela por aqui**). A miniatura ganha uma borda dourada e passa a funcionar como um controle remoto da tela original:

- **Clique, clique duplo, botão direito, arrastar e rolar** na miniatura acontecem no ponto correspondente da tela espelhada. O cursor volta sozinho para onde estava.
- Depois do clique, o que você **digitar** vai para o app que foi clicado na outra tela.
- O **painel lateral** continua funcionando: dá para trocar de monitor e desligar o controle a qualquer momento.
- Para **mover a miniatura**, arraste pela faixa do alto dela ou segure **⌘** enquanto arrasta.
- Para abrir o **menu do Retrovisor**, use **⌃ clique** (ou **⌥ + botão direito**).
- Passar o mouse por cima não é repassado (menus que abrem só com *hover* não aparecem).

Na primeira vez, o macOS pede a permissão de **Acessibilidade** (*Ajustes do Sistema › Privacidade e Segurança › Acessibilidade*): ela é o que permite ao app clicar por você.

As telas são numeradas **da esquerda para a direita**, conforme a disposição em Ajustes › Telas.
As miniaturas, com posição, tamanho e tela escolhida, voltam do jeito que estavam quando você reabre o app.
No ícone da barra de menus dá para ligar **Abrir ao iniciar o Mac**.

O Retrovisor não aparece no Dock: ele vive no ícone da barra de menus, no alto da tela.

## Compilar a partir do código

Num Mac com as ferramentas de linha de comando do Xcode (`xcode-select --install`):

```bash
./scripts/build.sh
open build/Retrovisor.app
```

A cada envio para o branch `main`, o GitHub Actions compila o app num Mac e publica uma versão nova em *Releases*.

## Como funciona

Swift + AppKit, usando o **ScreenCaptureKit** da Apple para capturar a tela escolhida já no tamanho da miniatura (leve para o processador). As próprias miniaturas são excluídas da captura, para não haver o efeito "espelho dentro do espelho".
