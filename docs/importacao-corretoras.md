# Importação B3, XP e UBS — 2.0 (212)

Atualização: o [build 215](importacao-agrupada-build-215.md) apresenta revisão por grupos, amplia correspondências automáticas seguras e permite confirmar remoções em lote no escopo identificado. As regras de identidade e integridade abaixo continuam sendo a referência dos formatos; a revisão linha a linha fica reservada às exceções.

Em Importar investimentos, escolha a instituição. Se a carteira é familiar, confirme o titular do extrato. A leitura acontece no dispositivo. O arquivo original não é alterado nem enviado ao servidor do desenvolvedor; no modo Família os registros confirmados seguem a sincronização iCloud existente.

## Formatos

- **B3**: Posição, Movimentação ou Negociação em XLSX/CSV. A data-base deve ser conferida. Movimentações não são aplicadas novamente sobre as quantidades da posição.
- **XP**: Posição Detalhada em XLSX. O cabeçalho fornece a data-base e a identidade da conta (armazenada como hash). Ações, FIIs, Tesouro, renda fixa e fundos são lidos pelos cabeçalhos das respectivas seções. O custo total é o valor aplicado ou preço médio multiplicado pela quantidade, quando informado pela XP. Fundos sem número de cotas têm saldo e custo total, sem preço unitário nem quantidade exibida. Internamente uma unidade técnica representa somente esse saldo.
- **UBS**: Holdings em XLS HTML (o formato do exemplo) ou XLSX com as mesmas colunas. Informe ticker, mercado NYSE/NASDAQ, nome estável para identificar a conta e data-base. Para Accenture, use **NYSE: ACN**, separadamente de eventuais BDRs. Ações adquiridas são consolidadas por ativo/conta e os lotes são preservados com data de aquisição no formato americano. O arquivo é tratado como texto; scripts e recursos remotos não são executados. XLS binário antigo requer nova exportação como XLSX.

Na UBS, avaliações precisam estar identificadas em BRL. O campo original Cost / Other Basis em USD é preservado por lote, sem inferir custo médio fiscal em reais ou converter pelo câmbio de hoje. O total disponível do relatório prevalece sobre diferenças de centavos por arredondamento dos lotes; divergências maiores interrompem a leitura. Se houver ações indisponíveis sem avaliação completa, a quantidade é preservada e o valor da posição fica pendente.

## Conferência para não duplicar

A prévia compara instrumento e instituição no patrimônio do titular escolhido. Identidades estáveis ou instrumento/conta conhecidos permitem atualização automática. Quando faltam identificadores, ou existem possíveis correspondências, é necessário escolher qual posição atualizar ou confirmar que é outro investimento. Duas linhas não podem substituir a mesma posição. Valores ou quantidades iguais não são usados como prova de identidade. CDBs sem código da emissão exigem conferência quando podem corresponder a títulos existentes. Contas com nomes diferentes também exigem revisão quando podem representar o mesmo ativo.

O ID da posição existente é preservado, mantendo titularidade e vínculos. Extratos antigos não substituem posições mais recentes. Custo total anterior só é preservado quando o novo arquivo não informa custo e a quantidade permanece igual.

A importação atualiza e acrescenta posições selecionadas; não remove automaticamente investimentos ausentes. Depois de uma venda ou transferência, revise as posições antigas na carteira. Isso permite importar uma corretora sem apagar ativos de outras instituições. Imóveis, dívidas, planos e rendas manuais são preservados.

Não são somados como novas posições ou renda recebida:

- Totais e subtotais do relatório.
- Ações XP em custódia remunerada já incluídas na posição. A quantidade emprestada é informativa e não prova a vigência do contrato.
- Proventos XP provisionados, inclusive os com data prevista igual ao dia do relatório.
- Concessões UBS futuras de RSU (Outstanding Awards).
- Caixa XP/UBS: confira e atualize o caixa consolidado separadamente para não somar um saldo já declarado.

Esses limites aparecem nas observações da prévia. Estes relatórios importam posições; não substituem o extrato de movimentações necessário para apuração histórica de compras/vendas e de rendimentos recebidos.

## Reimportação e reversão

Reimportar o mesmo arquivo com a mesma identificação não acrescenta patrimônio ou eventos. Um novo arquivo da mesma conta atualiza posições por identidade, mesmo com quantidades e preços diferentes. O histórico existente de importações permite desfazer as modificações do lote. Havendo edição posterior dos mesmos registros, a reversão exige resolver o conflito para preservar os dados mais recentes. O modo Família mantém lotes, identidade e reversão por titular.

## Verificação

Os arquivos pessoais foram lidos localmente pelo ImportProbe, sem aplicação à carteira real e sem inclusão no repositório. Testes fictícios verificam seções, moedas, datas, arredondamento, RSUs, custódia, reimportação, contas, B3 ↔ XP, custo, reversão e separação familiar. Para validar outro relatório sem modificar a carteira:

```sh
swift run --package-path Packages/InvestCore ImportProbe --broker xp /caminho/PosicaoDetalhada.xlsx 25/11/2026
swift run --package-path Packages/InvestCore ImportProbe --broker ubs /caminho/Holdings.xls 25/11/2026 ACN NYSE
```
