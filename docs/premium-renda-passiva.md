# Oferta futura de dados — iNVEST 2.0

Pesquisa realizada em 25/11/2026. Nesta entrega não há assinatura, paywall, checkout ou token de serviço no aplicativo. O usuário continua podendo guardar sua própria chave no Keychain.

| Prioridade | Recurso | Dados e integração futura |
|---|---|---|
| 1 | Calendário anunciado de ações | `/api/v2/stocks/dividends`: data-com, pagamento, valor original por ação e identificação do evento. Confrontar com quantidade histórica na data-com. Não usar quantidade atual retroativamente. |
| 1 | Calendário e regularidade de FIIs | `/api/v2/fii/dividends`: distinguir rendimento de amortização e `rawRate` de `rate`. Datas aproximadas de informes precisam de indicação de origem. |
| 2 | Saúde da renda de FIIs | `/api/v2/fii/properties`, relatórios e carteira: vacância, inadimplência, concentração, referência trimestral e atraso da divulgação. |
| 2 | Sustentação dos dividendos | Demonstrações de caixa, lucro e dívida: evolução temporal, pagamentos recorrentes e extraordinários; sem transformar um indicador isolado em recomendação. |
| 3 | Exposição indireta | Carteira dos FIIs e emissores para concentração consolidada. Faltas de cobertura devem ficar visíveis. |
| 3 | Conciliação assistida | Eventos corporativos sugeridos, nunca aplicados sem conferir titularidade, escala, data e custo atribuído. |

Ações: https://brapi.dev/docs/acoes/dividendos
FIIs: https://brapi.dev/docs/fiis/dividendos
Imóveis dos FIIs: https://brapi.dev/docs/fiis/imoveis
Planos: https://brapi.dev/pricing

Na tabela consultada: Startup tem 150 mil chamadas/mês e até um ano de histórico; Pro tem 500 mil, mais de dez anos e FIIs detalhados. Cotação tem atraso de atualização; não vender como tempo real. Esses limites e o preço devem ser reconfirmados antes de contratar. A assinatura anual mostrava equivalentes de R$ 99,99/mês e R$ 116,66/mês respectivamente, cobrados anualmente; isso não define o preço de uma assinatura do iNVEST.

Para oferecer dados incluídos: backend com segredo fora do cliente, autenticação, cache por ativo/período, limites por usuário, tratamento de 401/403/429, orçamento de chamadas e monitoramento de cobertura. Exemplo: 1.000 usuários × 20 ativos × 30 atualizações individuais/mês = 600 mil consultas antes de batching/cache, excedendo a cota Pro consultada. O desenho comercial exige medir consumo e validar condições com o provedor, além de StoreKit, restauração de compras, privacidade e custos da infraestrutura.

A brapi não fornece a carteira B3 do usuário. Proventos anunciados nunca substituem o extrato de pagamentos; a conciliação por evento evita contar o mesmo recebimento duas vezes. Dados de mercado não determinam automaticamente renda futura sustentável.
