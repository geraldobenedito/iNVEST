# Patrimônio e renda recorrente — 2.0 (214)

Implementado em 26/11/2026. Esta descrição atualiza a experiência documentada no build 207.

## Início e detalhes dos bens

O patrimônio líquido continua em primeiro lugar: ativos avaliados + caixa confirmado − dívidas. A composição apresenta os valores brutos e as dívidas separadamente. Avaliações ausentes mantêm o total parcial; não são substituídas por zero.

A renda recorrente tem um cartão próprio, com proventos dos papéis, aluguel mensal informado e outras rendas passivas recorrentes. O extrato efetivamente recebido continua em Renda, organizado por ano, mês e lançamento. Uma estimativa mensal não cria recebimentos no extrato.

Para papéis ainda na carteira, a referência é a soma dos proventos recebidos nos 12 meses completos anteriores ao mês atual, dividida por 12. Uma renda periódica explicitamente cadastrada e vinculada substitui essa média para o respectivo ativo. O aplicativo mostra método e período; histórico ou cobertura incompletos são identificados como parciais. Recebimentos de ativos vendidos permanecem no extrato, sem compor a estimativa dos ativos atuais.

Para imóvel ocupado com finalidade Aluguel, utiliza-se o aluguel mensal informado do imóvel inteiro × participação detida. No modo família, aplica-se também a distribuição entre os integrantes. Se já existe um lançamento recorrente vinculado, ele é usado no lugar do contrato para evitar duplicação. Seu prazo e sua própria titularidade são respeitados; um lançamento encerrado não faz o aluguel do contrato reaparecer automaticamente. Imóvel vago não gera estimativa de aluguel.

As taxas mensal e anual dividem somente a renda dos ativos classificados como distribuidores pelo valor bruto avaliado desses mesmos ativos. A anual corresponde à mensal × 12, sem capitalização. Custos recorrentes passivos são apresentados separadamente, com renda líquida; dívidas e custos não reduzem o denominador desse indicador. Outras rendas sem vínculo a um bem entram no total, mas não na taxa sobre ativos. Esse indicador não representa rentabilidade total nem promessa de recebimento futuro.

Os atalhos abrem Todos, Geram renda ou Demais bens. CDB, LCI/LCA, Tesouro Selic e títulos sem cupom têm sugestão de acumulação; títulos com juros semestrais, FIIs e ativos com evidência de distribuição têm sugestão de geração de renda. A classificação pode ser revisada. Instrumentos ambíguos permanecem a classificar. Os cupons do Tesouro são distintos do principal: referências oficiais [B3](https://www.b3.com.br/pt_br/produtos-e-servicos/tesouro-direto/tesouro-direto/perguntas-frequentes/) e [Tesouro Direto](https://www.tesourodireto.com.br/b/o-que-sao-juros-semestrais-).

## Bens individuais e em conjunto

Bens financeiros e imóveis permitem participações explícitas de vários integrantes, somando 100%. O bem aparece uma única vez na família; a visão individual aplica a participação. Há identificação de bem individual ou adquirido em conjunto e filtros correspondentes. Os totais desses filtros são valores brutos dos bens e caixa, antes de dívidas.

Titularidade econômica do bem, recebimentos e registros fiscais são independentes. Alterar a participação do bem não divide automaticamente os movimentos ou o custo fiscal de uma pessoa. A importação sobre posição conjunta exige confirmação de que o arquivo contém o valor integral; a conciliação preserva as participações, sem multiplicar o total. A repetição do lote é idempotente e a reversão mantém a conferência de alterações posteriores.

## Renda desejada e plano

O plano tem quatro passos: renda desejada, datas/aportes, hipóteses e revisão. Em renda desejada, Calcular renda desejada abre um assistente opcional de seis passos: casa, dia a dia e deslocamento, saúde, dependentes, viagens/qualidade de vida e total.

O assistente considera aluguel ou prestação, condomínio, IPTU, contas, alimentação, carro, transporte, seguros, saúde, escola, cuidados, viagens e reserva. Valores anuais são normalizados por 12. Os custos de dependentes entram uma única vez nesse cálculo. Nome e nascimento são opcionais; informações antigas são preservadas e auxiliam o preenchimento inicial. Campos de dinheiro usam máscara monetária.

O total só altera a renda desejada ao tocar Usar esta renda desejada. Cancelar preserva o plano. Despesas e dependentes são auxiliares desse cálculo, sem adicionar custos novamente à projeção futura. Editar esses auxiliares isoladamente não desloca a referência da projeção. O total escolhido já deve representar o padrão de vida desejado; o aplicativo não infere custos futuros dos filhos. A aba Renda desejada mantém o detalhamento disponível para revisão.

As hipóteses explicam crescimento do patrimônio e renda distribuível com exemplo monetário. Três perfis ilustrativos facilitam o preenchimento; ajustes personalizados ficam em uma seção opcional. Todos os valores são apresentados em poder de compra de hoje, sem exigir um campo de inflação adicional. A confirmação explícita das hipóteses continua obrigatória. Os perfis não são previsões ou recomendações.

Na projeção, proventos financeiros já são representados pela taxa aplicada ao capital e não são descontados outra vez da necessidade de capital. Aluguéis e outros fluxos externos recorrentes selecionados entram separadamente. O plano permanece familiar quando a visão do patrimônio muda para um integrante.

## Compatibilidade e classificação B3

O parser B3 passa à versão 3: reconhece cupons, pagamentos de juros e remuneração de empréstimos. Débitos, provisões, previsões e devoluções de principal não são renda recebida. Para atualizar a classificação de movimentações importadas anteriormente, reimporte o arquivo; as identidades estáveis evitam duplicar os mesmos movimentos.

Atualize ambos os aparelhos da família para 2.0 (214) antes de validar os novos campos e participações. Não há alteração de esquema CloudKit nem necessidade de recriar a família. O build 211 não interpreta os campos novos das corretoras e não deve ser usado para testar o documento atual.

## Verificação

137 testes do núcleo e 7 testes de interface passaram. O archive Release 2.0 (214) foi gerado com assinatura local Apple Development e CloudKit Production. Não houve publicação no TestFlight, instalação física, alteração de carteira real ou homologação entre duas contas nesta etapa.
