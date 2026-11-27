# Bens e renda por tipo — 2.0 (216)

26/11/2026. A tela Bens e renda organiza os itens por Ações, FIIs, Imóveis, Renda fixa, Exterior e ETFs, Fundos e Outros. A classificação vem dos dados já cadastrados/importados: posições financeiras imobiliárias ficam em FIIs; imóveis físicos têm seu próprio grupo. Caixa entra em Outros. Fundos são reconhecidos pela descrição ou pelo formato de fundo sem cotas informado pela XP. Registros não identificados continuam em Outros, sem supor que todo código terminado em 11 é um FII.

O tipo do bem é independente de sua finalidade: um imóvel pode gerar aluguel, acumular valor ou ser de uso pessoal. Todos, Geram renda e Demais bens continuam filtrando a finalidade; na família, Individuais e Em conjunto continuam filtrando a titularidade.

## Gráficos e detalhes

A visão Patrimônio usa um gráfico de rosca para comparar a participação dos tipos no valor bruto avaliado, antes das dívidas. A visão Renda mensal usa barras horizontais para comparar a renda bruta mensal estimada dos bens vinculados, antes dos custos. Tipos e valores também são apresentados em texto e controles de pelo menos 44 pontos, sem depender apenas de cor.

Tocar em uma fatia, barra ou tipo da legenda filtra a lista e abre o grupo correspondente. A opção Mostrar todos remove o filtro de tipo. O gráfico e o resumo superior continuam comparando todos os tipos da seleção de finalidade/titularidade; o filtro de tipo altera os detalhes abaixo. Cada grupo mostra quantidade, valor avaliado, renda estimada e indicação de parcialidade. Os bens são apresentados em grupos expansíveis, com os mesmos vínculos, participações, datas, métodos e edição de finalidade anteriores.

Os valores já chegam ponderados pela visão familiar/individual. A agregação não reaplica percentuais nem duplica o bem conjunto. Renda sem vínculo a um bem não compõe este gráfico; permanece no resumo geral de renda correspondente.

## Dados ausentes e significado

O patrimônio usa somente avaliações conhecidas. Um grupo inteiro sem avaliação mostra Sem avaliação; um grupo parcialmente avaliado informa a parcialidade. Os percentuais têm como denominador o total conhecido desta seleção.

A renda continua usando os proventos dos 12 meses completos anteriores divididos por 12, ou a renda periódica informada; aluguéis usam o valor mensal informado e a participação. Os gráficos não criam recebimentos nem alteram o extrato. Ausência de informação não vira renda zero: sem estimativa, o grupo não tem barra; zero explicitamente conhecido continua zero. Histórico incompleto mantém o rótulo de renda parcial. A participação na renda conhecida é diferente da taxa de rendimento do patrimônio.

Ocultar valores remove os gráficos numéricos e oculta valores e percentuais financeiros das respectivas legendas e textos de acessibilidade. Os tipos permanecem identificáveis. Alterar a visão familiar ou os filtros invalida o snapshot antes de apresentar os novos dados; resultados assíncronos antigos são descartados.

## Implementação e compatibilidade

Classificação e agregação são modelos de apresentação, sem novos campos persistidos na carteira nem alteração de schema CloudKit. A agregação e a ordenação ocorrem em segundo plano sobre o dashboard já calculado. Abrir grupos, tocar nos gráficos ou filtrar um tipo não reconstrói a projeção familiar.

Gráficos nativos Swift Charts, compatíveis com o deployment target existente. Referência: [Apple SectorMark](https://developer.apple.com/documentation/charts/sectormark). A rosca tem no máximo sete tipos e somente valores positivos; a comparação de renda usa barras com rótulos de tipo e valores textuais.
