<p align="center">
  <img src="docs/icone.png" width="128" alt="Ícone da Coruja SBRLogic: uma coruja num galho, de noite">
</p>

<h1 align="center">Coruja SBRLogic</h1>

<p align="center">
  Decide se o seu Mac dorme ou continua ligado quando você fecha a tampa.<br>
  Num clique, na barra de menu, sem precisar de Terminal.
</p>

<p align="center">
  <a href="https://github.com/SBRLogic/coruja-sbrlogic/releases/latest/download/Coruja-SBRLogic.dmg"><b>⬇️ Baixar a Coruja</b></a><br>
  <sub>Grátis · macOS 12 ou mais novo · MacBooks de 2015 pra cá, Intel ou Apple Silicon</sub>
</p>

---

## Por que ela existe

Quem chega no Mac vindo do Windows leva um susto: **fechou a tampa, o Mac dorme.** O download para, a música para, a planilha que estava processando para, a chamada cai.

No Windows tem uma opção clara pra isso ("ao fechar a tampa: não fazer nada"). No Mac, não. O único jeito é um comando escondido no Terminal, que quase ninguém conhece:

```
sudo pmset -a disablesleep 1
```

E ele tem uma pegadinha: se você esquecer ligado, o Mac continua sem dormir de tampa fechada, até dentro da mochila, esquentando e gastando bateria.

A Coruja nasceu dessa dificuldade de quem está começando no Mac. Ela coloca essa escolha num botão e cuida pra você não esquecer o Mac ligado sem querer.

## Como ela funciona

Depois de instalada, aparece uma corujinha na barra de menu, lá em cima, perto do relógio. De longe ela já avisa o que vai acontecer se você fechar a tampa:

| | |
|---|---|
| <img src="docs/barra-acordada.png" width="44" alt="Coruja de olhos abertos"> | **Olho aberto:** pode fechar a tampa que o Mac continua ligado. |
| <img src="docs/barra-dormindo.png" width="44" alt="Coruja de olhos fechados"> | **Olho fechado:** fechou a tampa, o Mac dorme (o normal do Mac). |

Clique na coruja pra abrir o painel:

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/painel-escuro.png">
    <img src="docs/painel-claro.png" width="330" alt="Painel da Coruja: modos, bateria, temperatura, monitor da máquina e opções">
  </picture>
</p>

### Os modos

| Modo | Quando usar |
|---|---|
| **Dormir ao fechar** | O jeito normal do Mac. |
| **Ficar acordado** | Você vai fechar a tampa, mas quer que tudo continue: download, música, um programa trabalhando. |
| **Só na tomada** | Ligado quando está no carregador. Tirou da tomada, volta a dormir. |
| **Por um tempo** | 30 min, 1 h, 2 h ou 4 h. Acabou o tempo, o Mac dorme sozinho, mesmo de tampa fechada. |
| **Até um processo terminar** | Você escolhe o programa que está trabalhando (um vídeo exportando, um download, um script). Quando ele termina, o Mac dorme. |

### As proteções, que já vêm ligadas

- **Bateria acabando:** chegou no limite (15%, dá pra mudar) fora da tomada, a coruja deixa o Mac dormir.
- **Mac esquentando:** se ele ficar quente demais, por exemplo fechado numa mochila, ela deixa dormir pra esfriar.
- **Tela travada:** quando você fecha a tampa com o Mac ligado, a tela é travada. Ninguém abre e usa.
- **Fechou a Coruja, voltou ao normal:** sair do app devolve o comportamento padrão do Mac.

### Energia

- **Modo Pouca Energia** num clique: Nunca, Na bateria, Abaixo de 20% ou Sempre. "Abaixo de 20%" é da coruja: liga sozinho quando a bateria cai de 20% e desliga quando você volta pra tomada.
- **Quanto falta:** o chip da bateria mostra quanto ela ainda dura ("4h22") ou quanto falta pra encher.
- **Carregador:** a potência do carregador ligado, e um aviso se ele não der conta (na tomada, mas com a bateria descendo).
- **Quem está gastando bateria:** os apps que mais puxam energia agora, a mesma medida da aba Energia do Monitor de Atividade.

### Saúde da bateria

A coruja mostra quanto a bateria ainda guarda do que guardava nova (o mesmo número de "Capacidade Máxima" dos Ajustes do Sistema), quantos ciclos de carga ela já fez e a temperatura dela.

E avisa quando está acontecendo alguma coisa que vicia a bateria:

- **Calor:** bateria quente carregando (38 °C ou mais) ou muito quente (42 °C ou mais).
- **Sempre cheia:** horas seguidas em 100% na tomada.
- **Quase zero:** chegou a 10% fora da tomada.

O aviso aparece no painel e vira notificação, no máximo uma a cada 6 horas de cada tipo. Dá pra desligar as notificações em **Ajustes**. O painel também tem umas dicas rápidas de como não viciar a bateria.

### Extras

- **"Hu-hu":** um piado quando você fecha a tampa e o Mac fica ligado. Assim você tem certeza sem precisar abrir.
- **Cafezinho** (o botão da xícara, no rodapé do painel): impede a tela de apagar sozinha. Bom pra apresentação e pra ler sem mexer no mouse.
- **Máquina agora:** um Monitor de Atividade de bolso, com CPU, memória, disco, rede e temperatura.
- **Travar e ejetar:** no rodapé do painel, um botão trava a tela na hora e outro ejeta todos os discos externos (pendrive, HD) pra você poder tirar o cabo.
- **Diário da tampa:** quanto tempo ela ficou fechada, quanto de bateria foi e se o Mac dormiu.
- **Atualiza sozinha:** quando sai uma versão nova, a coruja baixa, troca e reabre. Você não precisa fazer nada.

### A janela grande e o Pro

O botão ⤢ no canto do painel abre a **Coruja completa**: uma janela, que vai pra tela cheia, com o painel de sempre e os recursos do **Pro**.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/janela-escuro.png">
    <img src="docs/janela-claro.png" width="760" alt="Janela grande da Coruja: o painel de sempre e os cartões do Pro">
  </picture>
</p>

- **Tempo:** temperatura agora, chuva na próxima hora e previsão de 4 dias da cidade que você escolher. Os dados são do MET Norway, o instituto de meteorologia da Noruega.
- **Notícias:** manchetes do Google Notícias por tema (Brasil, Mundo, Economia, Esportes, Tecnologia...) e, se quiser, só da sua cidade. Um clique abre a notícia no navegador.
- **Histórico da bateria:** gráfico de carga e temperatura dos últimos 7 dias. A coruja anota a bateria a cada 15 minutos, no seu Mac, desde que você instala.
- **Ajustes "Vim do Windows":** rolar igual ao Windows, tocar pra clicar, F1 a F12 como teclas normais, mostrar a extensão dos arquivos e prints numa pasta Capturas.
- **E-mails principais:** os mais recentes da caixa Destaques do Outlook e da caixa principal do Gmail, com os não lidos em destaque. Um clique abre o e-mail.
- **Agenda:** os compromissos dos próximos 7 dias do Outlook e do Google Agenda, separados por dia, com o próximo em destaque e o link da reunião a um clique.
- **Dinheiro:** dólar, euro e bitcoin com a variação do dia (AwesomeAPI) e Selic, CDI e IPCA de 12 meses, direto do Banco Central.
- **Feriados:** os próximos feriados nacionais e quantos dias faltam (BrasilAPI).
- **Lembretes:** uma lista simples das coisas do dia, que fica só no seu Mac.
- **Saúde:** último batimento, batimento em repouso, passos do dia e sono da noite, do Apple Watch e do iPhone, por um atalho do iPhone (veja [Saúde pelo iPhone](#saúde-pelo-iphone)).
- **Fones e acessórios:** a bateria dos AirPods (esquerdo, direito e estojo) e de mouse e teclado Bluetooth ligados ao Mac.

Pra e-mails e agenda, você conecta a conta pelo login da própria Microsoft ou do Google (a coruja nunca vê sua senha). A coruja só lê, fala direto com a Microsoft e o Google do seu Mac, e nada passa pelo servidor da SBRLogic. A chave que mantém a conexão fica no Keychain. O Gmail ainda está em teste no Google: só funciona pras contas liberadas até a verificação do app.

Você escolhe o que aparece no botão **Escolher cartões**, no topo da janela: liga e desliga cada cartão, separado por assunto (Pessoal, Dinheiro, Notícias e tempo, Mac). Os cartões se arrumam sozinhos em duas colunas.

**Letreiro na barra de cima:** ao lado da coruja, um texto que troca a cada 5 segundos entre hora, tempo da sua cidade, dólar, próximo compromisso e próximo feriado. Você escolhe o que entra no mesmo menu. No macOS 26 em diante, se a coruja sumir no grupo escondido da barra, clique no « e arraste a coruja segurando ⌘ pra perto do Wi-Fi.

**Aviso de compromisso:** faltando 10 minutos pra um compromisso, a coruja fica de cabeça pra baixo na barra, balançando e piscando, e chega uma notificação. Um clique nela e ela volta ao normal. No menu Escolher cartões, "Ver como a coruja avisa" mostra como é.

### Saúde pelo iPhone

O Mac não recebe os dados do app Saúde (a Apple só libera no iPhone, iPad e Apple Watch). Por isso o cartão Saúde lê um arquivo que um atalho do iPhone grava no iCloud Drive. Monta uma vez, leva uns 5 minutos:

1. No iPhone, abra o app **Atalhos** e crie um atalho novo chamado **Coruja Saúde**.
2. Adicione **Buscar Amostras de Saúde**: tipo **Frequência Cardíaca**, ordenar por data de início, mais recente primeiro, limite 1. Depois **Obter Detalhes de Amostras de Saúde** › **Valor**.
3. Faça o mesmo com **Frequência Cardíaca em Repouso**.
4. Adicione **Buscar Amostras de Saúde** do tipo **Passos** com data de início **hoje** e depois **Calcular Estatísticas** › **Soma**.
5. Adicione **Buscar Amostras de Saúde** do tipo **Análise do Sono** dos **últimos 1 dia**, só os estágios de sono (sem "Na cama" e "Acordado"), depois **Obter Detalhes** › **Duração** e **Calcular Estatísticas** › **Soma**.
6. Adicione **Dicionário** com as chaves `batimento`, `repouso`, `passos` e `sono`, cada uma com o resultado do passo certo.
7. Adicione **Salvar Arquivo**: salve o dicionário em **iCloud Drive › Atalhos** com o nome `Coruja Saude.json`, com "Perguntar Onde Salvar" desligado e "Substituir se Existir" ligado.
8. Na aba **Automação**, crie automações de **Hora do Dia** (por exemplo 7h, 12h, 18h e 22h) que rodam o atalho **sem perguntar**.

A coruja lê o arquivo sempre que a janela abre. Aceita os números puros ou com texto ("72 bpm") e o sono em minutos, horas ou segundos. Fora de treino, o relógio manda os batimentos pro Saúde a cada poucos minutos, então o cartão mostra o último que o atalho pegou.

O Pro custa **R$ 14,90 por mês, no Pix ou no cartão**, direto na janela. No Pix, a coruja mostra o QR code, você paga no app do banco e ela destrava sozinha quando o Pix cai. No cartão, ela abre a página de pagamento da Efí no navegador (o número do cartão fica só lá) e destrava sozinha quando o cartão é aprovado. Faltando poucos dias pra vencer, ela avisa pra renovar. A licença também pode ser ativada colando uma chave.

## Como instalar (passo a passo)

1. **Baixe** o arquivo [Coruja-SBRLogic.dmg](https://github.com/SBRLogic/coruja-sbrlogic/releases/latest/download/Coruja-SBRLogic.dmg). Ele vai pra pasta Downloads.
2. **Abra** o arquivo baixado. Aparece uma janela com a coruja e um atalho pra pasta Aplicativos.
3. **Arraste** a coruja pra cima do atalho Aplicativos.
4. **Abra a coruja:** no Finder, menu **Ir > Aplicativos**, e dois cliques na Coruja SBRLogic.
5. **Na primeira vez, o Mac vai bloquear.** Aparece um aviso dizendo que a Apple não conseguiu verificar o app. Isso acontece com qualquer app que não vem da App Store e não é de um desenvolvedor pago da Apple. Feche o aviso (botão **Concluído** ou **OK**, nunca "Mover para o Lixo") e:
   - **macOS 13 ou mais novo:** abra **Ajustes do Sistema > Privacidade e Segurança**, role até o fim e clique em **Abrir Mesmo Assim**.
   - **macOS 12:** abra **Preferências do Sistema > Segurança e Privacidade > Geral** e clique em **Abrir Mesmo Assim**.

   Confirme com a sua senha. Isso só acontece uma vez.
6. **Procure a coruja na barra de menu**, lá em cima, perto do relógio, e clique nela.
7. **Na primeira vez que você trocar de modo, ela pede a senha de administrador**, a mesma que você usa pra instalar programas. É normal: o macOS só deixa mexer no sono do Mac com essa permissão. Nas perguntas abaixo tem exatamente o que ela libera.

## Perguntas comuns

<details>
<summary><b>Instalei e não estou vendo a coruja na barra de menu.</b></summary>

Nos MacBooks com o "entalhe" da câmera no meio da tela, quando há muitos ícones na barra, alguns ficam escondidos atrás dele. Feche apps da barra que você não usa, ou segure a tecla ⌘ (Command) e arraste os ícones pra mudar de lugar.
</details>

<details>
<summary><b>Dá pra tirar a coruja (e os outros ícones) da barra de cima?</b></summary>

Dá. Clique na coruja > **Ajustes** e desligue **Mostrar a coruja na barra de cima**: ela passa a morar no Dock, como um app comum, e tudo fica na janela grande. Pra voltar, abra a janela pelo Dock e ligue de novo.

Os ícones dos outros apps quem esconde é o próprio macOS, e a coruja leva você direto lá em **Ajustes > Esconder ícones de outros apps…**. No macOS 26 em diante é **Barra de Menus > Permitir na Barra de Menus**, com uma chave por app; na mesma tela dá pra esconder a barra inteira, que só aparece quando você leva o mouse lá em cima. Do 13 ao 15 abre a Central de Controle, onde saem os ícones do sistema (Wi-Fi, Bluetooth, som).
</details>

<details>
<summary><b>Por que ela pede a minha senha? É seguro?</b></summary>

O macOS só deixa mudar o que acontece ao fechar a tampa com permissão de administrador. A coruja cria uma regra que libera, pro seu usuário, só os comandos do `pmset` que ela usa: os de sono da tampa (`disablesleep`) e os de Modo Pouca Energia (`lowpowermode`). Nada além disso. Dá pra remover quando quiser em **⋯ > Remover autorização do sistema**. E o código está todo aqui, aberto, pra qualquer um conferir.
</details>

<details>
<summary><b>Atualizei e ela pediu a senha de novo. É normal?</b></summary>

É, e só uma vez. Desde a versão 1.5 a coruja também mexe no Modo Pouca Energia, e a autorização antiga só cobria o sono da tampa. Ela pede a senha na primeira vez que você escolher uma opção de Modo Pouca Energia.
</details>

<details>
<summary><b>Deixar o Mac ligado de tampa fechada faz mal?</b></summary>

Não, desde que ele tenha como esfriar. É por isso que a coruja deixa o Mac dormir sozinha se ele esquentar demais ou se a bateria estiver acabando. Mesmo assim, evite deixar ligado dentro de mochila ou embaixo de coberta.
</details>

<details>
<summary><b>Preciso descarregar a bateria até o fim pra ela não viciar?</b></summary>

Não. Isso valia pras baterias antigas, de níquel. As de lítio, como a do MacBook, não têm esse "vício". O que gasta de verdade é calor, passar muito tempo em 100% e chegar perto de zero com frequência. A coruja avisa quando alguma dessas coisas está acontecendo.
</details>

<details>
<summary><b>Uso monitor externo e o Mac já ficava ligado de tampa fechada.</b></summary>

Com monitor externo e carregador ligados, o próprio macOS já mantém o Mac ligado (a coruja mostra "Modo monitor"). Ela faz diferença quando você está sem monitor ou na bateria.
</details>

<details>
<summary><b>Ela abre sozinha quando eu ligo o Mac?</b></summary>

Abre. Na primeira vez que você abre a coruja, ela já se coloca pra abrir junto com o Mac, e o macOS mostra um aviso de item de início adicionado. É de propósito: as proteções de bateria e calor só funcionam com ela aberta. Pra desligar: clique na coruja > **Ajustes > Abrir junto com o Mac**.
</details>

<details>
<summary><b>Como desinstalar?</b></summary>

1. Clique na coruja > **⋯ > Remover autorização do sistema**.
2. Em **Ajustes**, desligue **Abrir junto com o Mac**.
3. **⋯ > Sair**.
4. Arraste a Coruja SBRLogic da pasta Aplicativos pro Lixo.
</details>

<details>
<summary><b>O Mac parou de dormir ao fechar a tampa e a coruja não está aberta.</b></summary>

Abra a coruja e escolha **Dormir ao fechar**, ou saia dela pelo **⋯ > Sair**, que também devolve o normal. Se preferir, abra o app **Terminal** e rode o comando abaixo (ele pede a sua senha):

```
sudo pmset -a disablesleep 0
```
</details>

## Pra quem quer olhar o código

A Coruja são dois arquivos Swift, sem bibliotecas de terceiros: [Coruja.swift](Coruja.swift) (a coruja da barra e o painel) e [Janela.swift](Janela.swift) (a janela grande, o Pro e as licenças). Não precisa de Xcode: bastam as ferramentas de linha de comando da Apple (`xcode-select --install`).

```bash
./build.sh            # compila em build/
./build.sh instalar   # compila, instala em ~/Applications e abre
./build.sh pacote     # gera o .dmg universal (Intel + Apple Silicon) em dist/
"build/Coruja SBRLogic.app/Contents/MacOS/Coruja" --teste   # testes e leitura dos sensores, sem mexer no sono
```

Por dentro:

- **Tampa:** lida do kernel (`AppleClamshellState` no IORegistry), com aviso na hora em que abre ou fecha.
- **Manter ligado de tampa fechada:** `pmset disablesleep`, liberado em `/etc/sudoers.d/coruja`. O `caffeinate` não serve, porque não segura tampa fechada. A mesma regra libera o `pmset lowpowermode` do Modo Pouca Energia, e só esses argumentos exatos.
- **Quem gasta bateria:** a coluna POWER do `top`, somando os ajudantes de cada app no app dono.
- **Bateria, temperatura e máquina:** IOPowerSources, estado térmico do macOS, sensores de temperatura do Apple Silicon e contadores do sistema (CPU, memória, disco e rede).
- **Atualizações:** cada versão publicada tem um `coruja.json` e um `.zip` assinado com Ed25519. O app só instala o que confere com a chave pública embutida no código. A chave privada fica só com a SBRLogic, então ninguém publica uma versão falsa.

### Publicar uma versão (só quem tem a chave)

1. Suba `CFBundleShortVersionString` e `CFBundleVersion` no `Info.plist`.
2. Rode `./build.sh publicar "o que mudou"`.

Licenças do Pro são um JSON assinado com outra chave Ed25519, separada da de atualização (item `coruja-sbrlogic-licencas` no Keychain), porque é ela que vai morar no servidor de pagamento. Pra emitir uma licença na mão:

```bash
security find-generic-password -s coruja-sbrlogic-licencas -a assinatura -w | "build/Coruja SBRLogic.app/Contents/MacOS/Coruja" --emitir-licenca pessoa@exemplo.com 30
```

A chave privada de atualização fica no Keychain de quem publica (item `coruja-sbrlogic`). Guarde um backup dela num gerenciador de senhas: sem ela, nenhuma versão nova é aceita por quem já instalou.

## Direitos

© 2026 SBRLogic. O código está aberto pra leitura, pra qualquer pessoa conferir como a coruja funciona. Não há licença de reuso: copiar, modificar ou redistribuir o código precisa de autorização da SBRLogic. Baixar e usar o app é livre e gratuito.
