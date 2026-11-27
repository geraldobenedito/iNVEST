# Jornada de patrimônio e renda — iNVEST 2.0 (207)

Atualização: a experiência e as regras atuais de renda recorrente, bens conjuntos e orçamento opcional estão em [Renda e patrimônio — build 214](renda-patrimonio-build-214.md). Este documento mantém o registro do build 207.

A navegação passa a Início, Patrimônio, Plano, Renda e Radar. Mercado fica disponível no Início e Radar; importação e perfil são acessíveis no cabeçalho. Cada aba preserva sua própria navegação, inclusive quando uma ação abre outra aba.

O Início apresenta patrimônio líquido, capital financeiro já construído, renda desejada, data, capital necessário nessa data e distância atual. A meta usa o mesmo relatório do Plano e Radar. Aportes futuros ajudam a projeção, mas não contam como patrimônio já construído. No modo família, o patrimônio acompanha o filtro selecionado; a meta e os compromissos permanecem familiares e são identificados assim.

Finalidades editáveis: distribui renda, acumula sem distribuição, uso pessoal/custo e a classificar. Sugestões usam recebimentos vinculados e finalidade imobiliária; ausência de recebimento não é evidência de acumulação. Percentuais usam ativos brutos avaliados, com dívidas apresentadas separadamente. Caixa desconhecido mantém o patrimônio parcial; caixa confirmado integra o patrimônio e só entra no plano se selecionado. Imóveis não são liquidados na projeção: somente rendas recorrentes classificadas e custos entram como fluxos. Saldos de dívida são considerados sem simulação futura de juros e amortização.

Renda tem ano → mês → registro. Recebido/pago e previsto são separados. Natureza e vínculo podem ser conferidos sem alterar o arquivo original. Ativos já vendidos podem ser vinculados como históricos; seus recebimentos continuam no histórico, sem gerar taxa sobre a base atual. Salário e movimentos de principal ficam fora da renda passiva. A taxa exibida é dinheiro recebido dividido pelo valor atual dos ativos classificados como distribuidores; não é rentabilidade nem dividend yield do provedor. Não se anualiza um mês. Os 12 meses completos excluem o mês corrente.

Cobertura é confirmada por titular e intervalo, persistida com uma assinatura dos registros atuais. Mudança, importação ou reversão que altere essa base invalida a confirmação. Meses ausentes não viram zero. Na visão familiar, todos os titulares selecionados precisam ter cobertura.

Aportes e retiradas são registros explicitamente confirmados, independentes das compras e vendas. Transferências entre familiares ficam fora do aporte familiar. Esses registros acompanham o compromisso e não acrescentam patrimônio ou caixa novamente. Uma referência opcional a evento importado é preservada se o evento desaparecer; o app solicita revisão. Remover uma importação continua desfazendo somente suas alterações, sem apagar confirmações independentes feitas depois.

O plano mantém uma referência datada quando salvo ou alterado. Importações atualizam o cenário sem mover essa referência. Cenários temporários permitem experimentar renda, aporte e idade de realização, por pessoa no modo família; somente “Adotar cenário” salva a mudança. Marcos anuais e data estimada usam valores em poder de compra de hoje. O histórico observado e comparação IPCA/CDI permanecem em Patrimônio, separados da projeção, porque snapshots de investimentos não representam todo o patrimônio líquido.

O armazenamento individual migra de schema 2/3/4 para 5 com cópia anterior preservada. Novas políticas, coberturas, aportes e referências são entidades independentes no protocolo familiar; são transportadas nos payloads CloudKit já existentes, sem novos tipos no servidor. Todos os participantes precisam usar a versão atualizada para interpretar os novos registros.
