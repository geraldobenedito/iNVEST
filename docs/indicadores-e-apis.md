# Indicadores e APIs do iNVEST

O aplicativo usa SwiftUI e Swift Charts para exibir dados reais de APIs atuais. Valores têm unidade, fonte, data de referência e horário da consulta. Um índice mensal, uma cotação e um fundamento contábil têm periodicidades distintas; a interface preserva essa distinção.

## Indicadores públicos

| Indicador | Fonte e contrato | Unidade |
| --- | --- | --- |
| Selic meta | Banco Central SGS 432 | Percentual ao ano |
| CDI anualizado | Banco Central SGS 4389 | Percentual ao ano, base 252 dias úteis |
| IPCA mensal | Banco Central SGS 433 | Variação percentual no mês de referência |
| IPCA em 12 meses | Banco Central SGS 13522 | Variação percentual em 12 meses |
| Dólar em reais | AwesomeAPI `USD-BRL` | Cotação de compra, BRL por USD |
| Euro em reais | AwesomeAPI `EUR-BRL` | Cotação de compra, BRL por EUR |
| Bitcoin em reais | AwesomeAPI `BTC-BRL` | Cotação de compra, BRL por BTC |

As séries SGS são consultadas em `https://api.bcb.gov.br/dados/serie/bcdata.sgs.{codigo}/dados`, com `formato=json`, `dataInicial` e `dataFinal`. A janela tem 370 dias, encerrada na data corrente em Brasília. Observações são ordenadas por data e referências futuras não são usadas. O último elemento de um array não é presumido como o dado mais recente.

A consulta de câmbio usa `https://economia.awesomeapi.com.br/json/last/USD-BRL,EUR-BRL,BTC-BRL`. `bid` é o valor exibido; `pctChange` é a variação informada pelo provedor. `timestamp` é validado como epoch em segundos, com suporte a respostas em milissegundos. O par de moedas precisa coincidir com o indicador solicitado. Não se utiliza o preço de venda como se fosse preço de compra.

O histórico de câmbio é consultado sob demanda em `/json/daily/{moeda}-BRL/60`. A falha de histórico não remove a última cotação válida. A série não é preenchida com pontos artificiais.

Fontes: [Selic no portal BCB](https://dadosabertos.bcb.gov.br/dataset/432-taxa-de-juros---meta-selic-definida-pelo-copom), [CDI SGS 4389](https://www3.bcb.gov.br/sgspub/consultarvalores/consultarValoresSeries.do?hdOidSeriesSelecionadas=4389&method=consultarGraficoPorId), [IPCA em 12 meses SGS 13522](https://www3.bcb.gov.br/sgspub/consultarvalores/consultarValoresSeries.do?hdOidSeriesSelecionadas=13522&method=consultarGraficoPorId), [AwesomeAPI](https://docs.awesomeapi.com.br/api-de-moedas).

## Fundamentos dos ativos

Ações usam `GET https://brapi.dev/api/v2/stocks/statistics?symbols={ticker}&mode=current`. São exibidos P/L, P/VP, dividend yield, EV/EBITDA, margem líquida e beta, conforme os campos efetivamente retornados. Razões percentuais são convertidas em percentual uma única vez; valores ausentes continuam ausentes.

FIIs usam `GET https://brapi.dev/api/v2/fii/indicators?symbols={ticker}`. Esse contrato tem estrutura própria e oferece P/VP, dividend yield em 12 meses, valor patrimonial por cota, patrimônio líquido e número de cotistas. Não é interpretado como se fosse o contrato de ações.

O app exibe o último balanço disponível ou a referência do fundo separadamente do horário da consulta. Renomes de ticker e referências futuras exigem revisão. Um valor baixo de P/L ou P/VP não gera automaticamente recomendação de compra.

As consultas autenticadas enviam a chave pessoal no header `Authorization`. Não há segredo de serviço embutido no código. PETR4, VALE3, ITUB4 e MGLU3 são exemplos de ações com acesso público de teste; HGLG11 e MXRF11 têm exemplos públicos na seção de FIIs. Outros ativos e índices dependem do plano e das regras do provedor. [Autenticação brapi](https://brapi.dev/docs/authentication), [especificação OpenAPI](https://brapi.dev/openapi.json).

## Interface e atualização

Mercado é uma área principal do aplicativo, com Panorama, Câmbio e cripto e Ativos. Cada indicador abre uma tela com gráfico de série real, períodos selecionáveis, exploração por toque, explicação e link da fonte. Fundamentos podem ser abertos também pelo detalhe de uma ação ou FII da carteira.

A página inicial contém um resumo de Selic, dólar e IPCA, além de um gráfico interativo da distribuição patrimonial. Indicadores públicos são consultados ao abrir o app ou a área Mercado; dados consultados há menos de 15 minutos são reaproveitados. Puxar a tela força atualização. O aplicativo não mantém consultas ilimitadas em background nem promete tempo real quando a fonte tem cache ou divulgação periódica.

O último dado válido é preservado quando uma fonte falha. O cache tem versão própria, validação de datas e fontes e fica separado da carteira. Valores antigos ou preservados após erro mostram sua referência. Cotações de mercado não sobrescrevem a posição importada da B3.

## Validação reproduzível

```sh
swift test --package-path Packages/InvestCore
swift run --package-path Packages/InvestCore MarketProbe /tmp/invest-live-indicators.json
```

O primeiro comando verifica regras e decodificadores com fixtures independentes da rede. O segundo usa as APIs reais e os mesmos clientes Swift do aplicativo.
