# Pesquisa de experiência para o iNVEST 2.0

O iNVEST reúne patrimônio, dados da B3 e acompanhamento da estratégia. A nova experiência coloca o valor da carteira e sua referência antes dos textos de apresentação, aproxima os gráficos dos números que explicam e organiza as ações por intenção. A identidade escolhida pelo proprietário continua sendo a logo preta e azul, com ícone ciano sobre azul profundo.

A avaliação visual de oito projetos da [galeria de investment apps do Dribbble](https://dribbble.com/tags/investment-app), em 24 de novembro de 2026, orientou as decisões abaixo. Foram abertas as páginas individuais, examinadas as imagens e observadas sequências de duas apresentações animadas. Os projetos são referências visuais e de interação; sua presença na galeria não demonstra usabilidade testada ou funcionamento de um produto lançado.

## Referências avaliadas

| Projeto e autoria | Observação nas telas | Aplicação no iNVEST |
| --- | --- | --- |
| [Fintech Investment Portfolio Mobile App, Ronas IT, 26849814](https://dribbble.com/shots/26849814-Fintech-Investment-Portfolio-Mobile-App) | Patrimônio em destaque, cartões menores para ativos e gráficos junto ao preço. A apresentação usa preto e acentos intensos. | Um painel financeiro central com hierarquia clara. A marca do iNVEST mantém seus próprios azuis e superfícies claras. |
| [Fintech Investment Portfolio Mobile App, Ronas IT, 26900344](https://dribbble.com/shots/26900344-Fintech-Investment-Portfolio-Mobile-App) | Sequência de introdução, saldo, ações e lista de favoritos. O valor principal ocupa pouco espaço vertical antes dos controles. | Cabeçalho compacto e ações agrupadas logo depois do patrimônio. Os resumos de renda e planos abrem seus destinos específicos. |
| [Invest app interaction, Taras Migulko](https://dribbble.com/shots/26946375-Invest-app-interaction) | A animação mostra busca, lista de ações e detalhes com métricas. A lista permite comparar nome, código e valor por linha. | Busca nativa, ordenação visível e filtros por classe com valor e quantidade. Os registros preservam instituição e quantidade. |
| [Investment app interaction, Taras Migulko](https://dribbble.com/shots/26869558-Investment-app-interaction) | Saldo geral e cartões de categorias aparecem como níveis distintos da carteira. | Separação entre total da carteira, total da seleção e distribuição por classe. Selecionar uma classe altera a lista e o subtotal. |
| [Crypto Investment App UI, Nixtio](https://dribbble.com/shots/26643542-Crypto-Investment-App-UI-Modern-Trading-Experience) | Superfícies claras, valor central, gráfico dominante e períodos próximos ao gráfico. | Histórico interativo no próprio resumo do patrimônio, com períodos e consulta por toque. As telas claras favorecem a leitura dos dados da B3. |
| [Equati, Taras Migulko e Emote Agency](https://dribbble.com/shots/25858079-Equati) | Uma ação principal por etapa, progressão explícita e agrupamento de detalhes secundários. | A importação conserva as duas etapas, a revisão e a confirmação fixa. No Radar, acompanhamento, alocação e planos ganham áreas próprias. |
| [Crypto Wallet and Portfolio, Nixtio](https://dribbble.com/shots/27722011-Crypto-Wallet-Portfolio-Mobile-App-UI-Design) | Saldo no topo, ações em uma faixa curta e categorias acima de uma lista compacta. | Menos apresentação entre abrir o app e consultar o dinheiro. Navegação e ações financeiras permanecem identificadas por texto. |
| [Fintech Dashboard, Sam Halpert e Awsmd](https://dribbble.com/shots/24562867-Fintech-Dashboard) | Cartões modulares distinguem indicador principal, mudança recente e ações secundárias. | Hierarquia entre patrimônio, renda e pendências. O Radar agrupa sinais por prioridade, evitando uma sequência de cartões com o mesmo peso. |

As aplicações propostas na terceira coluna são decisões para o iNVEST, derivadas da avaliação visual. Imagens, marcas, logotipos de empresas e textos promocionais das referências não foram incorporados ao aplicativo.

## Experiência implementada no build 204

### Hoje

O painel começa com um cabeçalho curto e o patrimônio atual, com quantidade de posições e data-base. A evolução fica no mesmo cartão, usando os snapshots salvos pela importação. Os períodos de um, três e seis meses e todo o histórico filtram esses registros. O toque no gráfico revela a data e o valor de uma observação; o total atual permanece identificado separadamente.

A variação mostrada é a diferença absoluta entre o primeiro e o último registro do período. Ela pode incluir aportes e retiradas. O aplicativo não a apresenta como rentabilidade, retorno de mercado ou comparação com CDI. Os períodos são calculados a partir do último snapshot disponível, inclusive quando a carteira está desatualizada ou offline.

Sem histórico, aparece a ação necessária para iniciá-lo. Um único registro não produz uma curva fictícia nem uma variação. Ao ocultar valores, o gráfico deixa de ser exibido e o total é substituído por marcadores também no conteúdo acessível.

### Carteira

Os filtros passam a mostrar classe, valor avaliado e quantidade de posições. A seleção exibe seu próprio total e sua lista. O menu permite ordenar por maior valor, nome ou instituição, mostrando a ordenação ativa. Posições sem avaliação conservam sua condição de dado ausente; uma classe integralmente não avaliada não ganha valor zero.

A distribuição usa gráfico e legenda lado a lado quando há espaço. Cada linha informa classe, participação e valor. Com texto de acessibilidade, os elementos ficam empilhados. Cores continuam acompanhadas por nomes e símbolos.

### Radar

As áreas Hoje, Alocação e Planos respondem a perguntas distintas: o que pede atenção, como a carteira se compara às metas e quais intenções precisam de confirmação. O resumo diário coloca sinais de atenção antes dos informativos. O cartão de planos na tela Hoje abre diretamente Planos; o atalho Radar abre a leitura do dia.

Os status continuam sendo registros de acompanhamento. O aplicativo não envia ordens nem replica os botões de compra, venda e transferência presentes em algumas referências.

## Critérios de aceitação

- Consultar patrimônio e referência antes de percorrer seções explicativas.
- Trocar períodos usando apenas os snapshots disponíveis e manter o valor atual distinto de valores históricos.
- Filtrar uma classe, conferir seu subtotal e restaurar a carteira inteira.
- Ordenar investimentos e identificar a ordenação ativa.
- Abrir Planos diretamente do resumo e alternar entre as áreas do Radar.
- Ocultar os números sem preservar o total real na descrição acessível do painel.
- Manter a primeira importação e os controles utilizáveis com texto ampliado e no iPad.
- Preservar versão pública 2.0, logo, ícone, importação B3 e dados existentes. Incrementar apenas o build para 204.

## Validação da implementação

O núcleo passou em **41 testes**, incluindo os períodos ancorados no último registro, a precisão decimal da variação e os casos de histórico vazio, único ou sem intervalo de datas. No iPhone Simulator, passaram **seis cenários**: períodos, privacidade, filtros e destino de planos; navegação geral e importação; primeira importação e atalhos; texto ampliado; cadastro, persistência e edição; posição sem avaliação. O novo fluxo de períodos, filtros e planos também passou no iPad Simulator. Os cenários afetados pelos refinamentos visuais foram repetidos.

O caso de posição sem avaliação verifica que o painel mostra “Sem avaliação”, sem transformar ausência de preço em patrimônio de R$ 0. As capturas usam a demonstração fictícia ou dados sintéticos de teste.

O archive Release para dispositivo foi gerado localmente sem assinatura, com versão pública **2.0** e build **204**. Não houve envio ao TestFlight.

- [Painel no iPhone](../audit/screenshots/hoje-build-204.png)
- [Painel no iPad](../audit/screenshots/hoje-ipad-build-204.png)
- [Carteira e filtros](../audit/screenshots/carteira-filtro-build-204.png)
- [Radar do dia](../audit/screenshots/radar-hoje-build-204.png)
- [Planos](../audit/screenshots/radar-planos-build-204.png)
- [Distribuição da carteira](../audit/screenshots/composicao-build-204.png)

## Limites da avaliação

Os conceitos de trading inspiram organização e apresentação, mas não fornecem evidência de segurança financeira, desempenho, acessibilidade completa ou satisfação dos usuários. Os testes do iNVEST verificam os fluxos implementados; uma rodada de uso com pessoas continua sendo a forma de avaliar entendimento e facilidade no cotidiano. Gráficos intradiários de ações, notícias por IA e execução de ordens não fazem parte desta atualização.
