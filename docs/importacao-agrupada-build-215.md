# Importação agrupada — iNVEST 2.0 (215)

26/11/2026. Substitui a revisão obrigatória linha a linha para as correspondências identificadas com segurança.

## Experiência

A revisão começa pelo resumo do arquivo e pelos grupos Atualizações, Novos investimentos, Ausentes no extrato e, quando necessário, Casos a conferir. Novos e atualizações já ficam selecionados. Os detalhes são expansíveis, com seleção por grupo e, opcionalmente, por item. A confirmação permanece no rodapé. Não há seletor de vínculo em cada linha da tela principal.

Casos com identidade insuficiente ou múltiplas correspondências ficam fora da importação por padrão, sem bloquear os demais itens. Seus registros existentes são preservados. A ação opcional Conferir este caso permite esclarecer somente uma exceção real; preço e quantidade iguais não estabelecem identidade.

O modo Família exige escolher o titular do extrato. Trocar o titular ou receber uma atualização da carteira gera uma nova análise, sem reutilizar correspondências do titular anterior. Atualizações de bens conjuntos usam uma confirmação única de que o arquivo contém o valor integral, preservando as participações.

## Correspondências automáticas

- Identidade estável reconhecida e conta/instrumento conhecidos continuam atualizando a mesma posição.
- Um único ativo listado da mesma instituição e titular pode ser associado entre B3 e corretora quando uma das fontes não informa conta. Duas contas explicitamente diferentes continuam separadas; múltiplos candidatos ou duas linhas destinadas à mesma posição não são escolhidos arbitrariamente.
- Títulos do Tesouro são comparados por tipo e vencimento, preservando a diferença entre principal e cupom. CDBs sem identificação da emissão continuam exigindo evidência adicional. Aplicações privadas XP com chaves de origem diferentes não são fundidas por terem o mesmo nome.
- Instituições e mercados distintos são preservados. Um BDR não é associado automaticamente à ação original nos EUA.
- O ID da posição reconhecida e seus vínculos são preservados; dados de custo seguem as regras anteriores de conciliação.

## Ausentes e remoção em lote

Ausência no arquivo não significa venda confirmada. O grupo compara somente o titular, instituição, conta explicitamente identificada e escopo do relatório. Na XP, a comparação é com a conta do relatório de posição; na B3, limita-se às classes representadas no arquivo; na UBS, ao instrumento identificado. Contas desconhecidas, candidatos ambíguos, avaliações posteriores e arquivos com avisos de linhas não lidas não geram sugestões destrutivas.

Os ausentes continuam no patrimônio até ativar Remover ausentes desta conta e confirmar a importação. Essa confirmação significa que o arquivo contém a posição completa no escopo comparado. Bens conjuntos ausentes são preservados e devem ser revistos na visão Família. Outras contas, instituições, pessoas, imóveis e registros manuais não relacionados não são removidos.

Remoções integram o mesmo lote reversível. Reimportação continua idempotente; desfazer restaura os registros financeiros e preserva alterações independentes. Havendo edição posterior dos mesmos registros, permanece o bloqueio de conflito. Não é criado um evento fictício de venda, renda ou imposto.

## Desempenho e concorrência

A análise é um snapshot imutável preparado em `Task.detached`. A projeção do titular, a normalização das identidades, a busca de correspondências e os textos de cada linha são calculados uma vez. Renderização, expansão, seleção e estado do botão não chamam `matches`, `resolve` ou projeção familiar. Grupos fechados não montam suas linhas.

A seleção resolvida e a aplicação dos cálculos são preparadas fora do MainActor ao confirmar. Uma revisão numérica do documento impede aplicar o resultado sobre uma carteira que mudou por edição ou sincronização enquanto o trabalho estava em andamento. Persistência/encaminhamento à fila familiar continuam no caminho transacional existente; o envio ao CloudKit permanece separado.

Referência de implementação: [Apple — Improving app responsiveness](https://developer.apple.com/documentation/xcode/improving-app-responsiveness).
