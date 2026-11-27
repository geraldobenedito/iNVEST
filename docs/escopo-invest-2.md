# iNVEST 2.0 produto e implementação

O iNVEST 2.0 reconstrói o aplicativo iOS para reunir patrimônio, dados importados da B3 e acompanhamento diário da estratégia. O projeto nativo mantém `xiz.iNVEST`, adota SwiftUI, requer iOS 17 ou posterior e mantém a versão pública em 2.0, incrementando apenas o build a cada conjunto de ajustes. A referência atual está em `config/version.json` (build 204 nesta atualização). A versão antiga permanece disponível no repositório como referência e fonte da migração de dados.

## Direção do produto

A tela inicial deve responder quanto está avaliado, de quando são os dados e o que merece atenção. A carteira detalha ativos e instituições. O Radar relaciona essa base a metas, concentração, vencimentos, caixa confirmado e operações planejadas. Proventos mostram eventos efetivamente importados, sem inventar recebimentos para completar gráficos.

A referência de acompanhamento foi o chat indicado pelo usuário, **Radar diário ARCA Geraldo**. Foram aproveitados os requisitos de conciliação, alocação por pilares, concentração por emissor e ativo, vencimentos, renda recebida, contexto de mercado e prevenção de operações duplicadas. Os valores privados da carteira e as sugestões antigas do chat não foram incorporados ao código nem às demonstrações.

As metas são editáveis. O ponto inicial distribui 25% por pilar; isso é uma configuração inicial, não a reprodução de uma recomendação individual. Cada usuário pode definir sua própria distribuição, inclusive uma classe adicional.

## Referências de produtos similares

Pesquisa em fontes dos próprios produtos em 24/11/2026:

| Produto | Referência observada | Aplicação no iNVEST |
| --- | --- | --- |
| Kinvo | Consolidação, alocação, proventos, metas e análises de rentabilidade | Separar carteira, renda e estratégia; explicar a base de cálculo |
| Gorila | Carteira, divisão por classe, extrato, comparação e integração B3 | Detalhar origem dos dados e permitir revisão por instituição |
| TradeMap | Carteira, conexão B3, acompanhamento e alertas de preço | Lista de ativos acompanhados e sinais com data de referência |

Fontes: [Kinvo](https://consolidador.kinvo.com.br/planos/), [Guia Gorila](https://guia.gorila.com.br/hc/pt-br/articles/57488672906907-Onde-encontro-cada-%C3%A1rea-do-Gorila-no-site-e-no-app), [Carteira TradeMap](https://faq.trademap.com.br/hc/pt-br/articles/1260804607889-Conhe%C3%A7a-os-principais-conceitos-do-M%C3%B3dulo-de-Carteira), [Alertas TradeMap](https://faq.trademap.com.br/hc/pt-br/articles/10217886758171-Como-criar-alertas-de-pre%C3%A7o).

O posicionamento escolhido é acompanhamento patrimonial com estratégia diária clara. Referências de concorrentes orientam a hierarquia das informações; o escopo não promete reproduzir todo o conjunto de recursos desses serviços.

## Design

Identidade escolhida pelo proprietário: wordmark preto com v azul e ícone ciano sobre gradiente azul profundo. A interface usa superfícies claras, cartões brancos, azul nas ações, ciano nos destaques sobre fundos escuros e tipografia nativa. Classes têm cores, nomes e símbolos próprios. A navegação usa cinco áreas: Hoje, Carteira, Mercado, Radar e Ajustes. A tela Hoje prioriza importar a primeira carteira ou consultar o patrimônio com histórico interativo e períodos. Oferece atalhos diretos à Carteira e ao Radar, e o resumo de planos abre a área Planos. A Carteira apresenta valores por classe e ordenação da seleção. O Radar separa leitura do dia, alocação e planos. O cartão de planos abre o Radar; os proventos abrem o histórico de recebimentos. O patrimônio tem composição interativa; o Mercado oferece séries e detalhes por toque.

Estados vazios orientam a próxima ação. Uma busca sem resultados permite limpar os filtros. A importação tem duas etapas, observações expansíveis e confirmação fixa no rodapé com quantidade e valor selecionados. Existe uma demonstração identificada como fictícia, mantida separada da carteira salva. Não há números financeiros artificiais na primeira abertura da carteira real. Valores podem ser ocultados, controles têm rótulos de acessibilidade e listas/atalhos se adaptam a texto ampliado.

## B3 e provedores de dados

A [B3 confirma](https://borainvestir.b3.com.br/objetivos-financeiros/organizar-as-contas/o-que-e-a-area-do-investidor-da-b3/) que a Área do Investidor permite exportar relatórios em Excel. A versão implementa leitura local de `.xlsx` e CSV, com cabeçalhos reconhecidos de posição, movimentação e negociação.

A importação tem seleção da data-base, prévia, avisos por linha, revisão de posições repetidas e confirmação da substituição da posição atual. Arquivos e movimentos já reconhecidos não são somados novamente. Movimentações não são aplicadas sobre um snapshot de custódia para evitar dupla contabilização. A posição não fornece custo fiscal; o app mantém esse custo desconhecido até que seja informado.

A [API da Área do Investidor B3](https://www.b3.com.br/main.jsp?lumA=1&lumII=8AE490CA80A9EFDC0180CCF2DD6C308C&lumPageId=8AE490CA80A9EFDC0180CCF1D1F51E52) requer contratação de licença e autorização do investidor. A conexão automática não está ativa: depende de contratação, credenciais, homologação e serviço de integração. A interface não simula um consentimento ou uma conexão que ainda não existem.

As cotações usam o contrato atual `GET /api/v2/stocks/quote` da [brapi](https://brapi.dev/docs/acoes/cotacao). O cliente valida preço positivo, moeda BRL, data e estabilidade do código solicitado. PETR4, VALE3, ITUB4 e MGLU3 são tickers de teste sem chave; outros ativos dependem da chave e do plano. Uma chave pessoal pode ser guardada no Keychain. Para distribuir acesso financiado pelo aplicativo, será necessário contratar o uso adequado e operar um backend que proteja a chave do serviço.

Os indicadores usam as séries SGS do Banco Central e a AwesomeAPI. A consulta SGS agora usa um intervalo encerrado no dia corrente em Brasília e escolhe a observação válida mais recente por data, independentemente da ordem da resposta. Isso corrigiu o problema encontrado na consulta antiga de último registro da Selic. Há Selic, CDI anualizado, IPCA mensal e em 12 meses, dólar, euro e Bitcoin, com data, fonte, histórico e cache. Fundamentos de ações e FIIs têm contratos próprios da brapi v2 e exibem a referência financeira separada da data da consulta. Consulte [Indicadores e APIs](indicadores-e-apis.md).

## Radar e evolução prevista

| Capacidade | Estado |
| --- | --- |
| Patrimônio com origem, data e indicação de avaliação parcial | Implementada |
| Metas por classe e desvios em reais e percentuais | Implementada |
| Concentração por posição e por emissor informado | Implementada |
| Vencimentos próximos e caixa livre confirmado separadamente | Implementada |
| Operações planejadas com status e prevenção de plano pendente duplicado | Implementada |
| Histórico de proventos importados | Implementada |
| Indicadores públicos na abertura, histórico interativo e cache | Implementada com BCB e AwesomeAPI |
| Cotações e fundamentos de ações e FIIs sob demanda | Implementada com brapi v2, sujeita ao plano e acesso |
| Lembrete local diário para abrir o Radar | Implementada; depende da permissão de notificações |
| Conexão automática à custódia B3 | Dependência externa; não contratada nesta execução |
| Pesquisa diária de notícias com resumo e efeitos sobre a carteira | Evolução de produto; requer fontes e serviço editorial ou de análise |
| Conciliação automática de ordens com execução e liquidação | Evolução; o status atual é confirmado pelo usuário após conferir evidências |
| Comparação de rentabilidade com benchmarks ajustada a fluxos | Evolução; snapshots não bastam para esse cálculo |
| IR, DARF, cálculo de garantias, negociação e assessoria | Fora da implementação atual |

O radar implementado é calculado por regras explícitas. Não usa uma API de IA e não reproduz recomendações antigas do ChatGPT como análises atuais. A arquitetura separa dados, regras e interface para permitir ampliar a inteligência sem misturar texto gerado com dados confirmados.

## Continuidade dos dados e privacidade

Na primeira abertura, a versão 2.0 procura `Documents/invest.db`. A migração abre o banco antigo apenas para leitura, conserva custos informados e identifica cotações como cache histórico. Um valor ausente não vira zero. A gravação nova usa JSON atômico com proteção de arquivo; o banco legado não é sobrescrito.

O aplicativo oferece exportação e restauração de backup e histórico de importações. A carteira e os arquivos são processados localmente. As consultas de mercado enviam tickers ao provedor, sem enviar quantidade ou patrimônio. O manifesto de privacidade e a tela de metodologia acompanham a implementação; a política pública e as respostas do App Store Connect devem ser preparadas para a distribuição efetiva.

## Prazo e publicação

O usuário informou em 24/11/2026 que recebeu o aviso da Apple cerca de três dias antes. A referência aproximada de fim de 90 dias é 19/02/2027; o prazo exato deve ser conferido na notificação. A [Apple exige uma atualização aprovada dentro do período](https://developer.apple.com/help/app-review/safe-and-trusted-store/app-store-improvements) para evitar a remoção pelo processo descrito.

Antes de submissão, é necessário validar a importação com extratos reais representativos, executar testes em aparelho físico, conferir o identificador e os registros na conta Apple, configurar assinatura, publicar a política de privacidade, preencher declarações e preparar os materiais de revisão. Compilação local e testes não equivalem à aprovação da App Store.
