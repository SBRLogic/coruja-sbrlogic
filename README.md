# Coruja SBRLogic 🦉

App de barra de menu pro Mac que decide o que acontece quando você fecha a tampa: o Mac dorme (padrão) ou continua ligado.

A coruja na barra mostra a resposta de bate-pronto. **Olho aberto:** pode fechar a tampa que o Mac segue ligado. **Olho fechado:** fechou, dormiu.

## Modos

| Modo | O que faz |
|---|---|
| Dormir ao fechar | Padrão do macOS. |
| Ficar acordado | Fecha a tampa e tudo continua rodando: download, dbt, render, música. |
| Só na tomada | No carregador fica ligado. Tirou da tomada, volta a dormir. |
| Por um tempo | 30 min, 1 h, 2 h ou 4 h. Acabou o tempo, o Mac dorme sozinho, mesmo de tampa fechada. |
| Até um processo terminar | Você escolhe um processo pesado (ex.: `dbt run`). Quando ele termina, o Mac dorme. |

## Proteções

- Bateria chegou no limite (15%, dá pra mudar) fora da tomada: volta a dormir.
- Mac esquentou (estado térmico sério): volta a dormir. É isso que salva o Mac esquecido ligado na mochila.
- Se a tampa já estava fechada quando uma proteção dispara, ou quando o tempo ou o processo acabam, ele manda o Mac dormir na hora.
- Saiu do app, o Mac volta ao sono normal. Ninguém fica de tampa fechada sem a coruja olhando.
- Trava a tela quando você fecha a tampa com o Mac ligado (dá pra desligar).

## Extras

- **Piado:** um "hu-huuu" quando você fecha a tampa e o Mac fica ligado, pra você saber sem abrir. O som é sintetizado na hora, não tem arquivo.
- **Cafezinho:** impede a tela de apagar sozinha, o mesmo que o KeepingYouAwake fazia. Fica lembrado mesmo depois de reiniciar.
- **Diário da tampa:** quanto tempo ficou fechada, quanto de bateria foi e se dormiu. Ao abrir a tampa chega uma notificação com o resumo.
- **Monitor externo + tomada:** o próprio macOS já fica ligado de tampa fechada. A coruja só avisa.
- **Atualiza sozinha:** ao abrir e uma vez por dia, confere a release mais nova no GitHub. Se tiver versão nova, baixa, confere a assinatura, troca o app e reabre. Dá pra forçar em ⋯ → Procurar atualização.
- **Máquina agora:** um Monitor de Atividade de bolso no painel, com CPU, memória, disco (espaço livre e, passando o mouse, leitura e gravação) e rede. A temperatura em graus aparece junto do estado térmico quando o Mac deixa ler os sensores.

## Como funciona por baixo

Sem monitor externo, o único jeito de o macOS não dormir de tampa fechada é `pmset disablesleep 1`, e isso exige root (`caffeinate` não segura tampa fechada).

Na primeira vez que você troca de modo, o app pede a senha de admin na janela do próprio macOS e cria `/etc/sudoers.d/coruja`, que libera **só** estes dois comandos pro seu usuário, sem senha:

```
/usr/bin/pmset -a disablesleep 0
/usr/bin/pmset -a disablesleep 1
```

Pra remover: menu ⋯ → Remover autorização (ou `sudo rm /etc/sudoers.d/coruja`).

A tampa é lida direto do kernel (`AppleClamshellState` no IORegistry, com aviso na hora em que abre ou fecha). Bateria vem do IOPowerSources e temperatura do `ProcessInfo.thermalState`. Nada sai do Mac.

## Build

Precisa só das Command Line Tools (`swiftc`). Sem Xcode e sem dependências: é um arquivo Swift só.
Roda do macOS 12 (Monterey) em diante, em Mac Intel e Apple Silicon: todo MacBook de 2015 pra cá.

```bash
./build.sh
```

```bash
./build.sh instalar
```

```bash
"build/Coruja SBRLogic.app/Contents/MacOS/Coruja" --teste
```

```bash
./build.sh pacote
```

O primeiro só compila em `build/`. O segundo compila, instala em `~/Applications` e abre. O terceiro roda os testes da regra e mostra o que os sensores estão lendo; não mexe no sono. O quarto gera o `.dmg` universal em `dist/`, pronto pra mandar pra alguém.

## Publicar uma versão nova

1. No `Info.plist`, suba `CFBundleShortVersionString` (ex.: 1.3) e `CFBundleVersion` (o número de build, sempre maior que o anterior).
2. Rode:

```bash
./build.sh publicar "o que mudou"
```

Ele compila pra Intel e Apple Silicon, gera o `.dmg`, assina o `.zip` e cria a release no GitHub. Quem já tem a coruja recebe sozinho em até um dia.

A assinatura usa uma chave Ed25519 guardada no Keychain (item `coruja-sbrlogic`). O app só instala o que foi assinado com ela, então nem quem mexer no GitHub consegue empurrar um app falso. **Guarde um backup dessa chave** num gerenciador de senhas: sem ela, nenhuma versão nova é aceita por quem já instalou. Pra ver a chave:

```bash
security find-generic-password -s coruja-sbrlogic -a assinatura -w
```

## Se der ruim

O Mac não dorme mais ao fechar a tampa e a coruja não está aberta:

```bash
sudo pmset -a disablesleep 0
```
