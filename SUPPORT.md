# Suporte do iNVEST

O iNVEST 2.0 ajuda a organizar investimentos, importar extratos da B3, XP e UBS e acompanhar patrimônio, proventos e estratégia no iPhone e no iPad.

## Como pedir ajuda

[Abra uma solicitação no repositório oficial do iNVEST](https://github.com/geraldobenedito/iNVEST/issues/new). Informe a versão e o build mostrados em Ajustes, seu modelo de dispositivo, a versão do sistema e os passos para reproduzir o problema. Não publique extratos, saldos, documentos, senhas ou chaves de API. Se enviar uma captura, oculte os dados pessoais e financeiros.

## Importar um extrato da B3

Na Área do Investidor da B3, exporte o relatório de posição ou movimentação para Excel (.xlsx). No iNVEST, toque em “Importar B3”, confira a data-base, escolha o arquivo e revise os registros antes de confirmar. CSV também é aceito. Arquivos PDF e Excel antigo (.xls) precisam ser exportados novamente em um formato compatível.

Após sua confirmação, a importação atualiza posições correspondentes e adiciona as novas, preservando posições que não aparecem no arquivo. Revise os ativos ausentes após vendas ou transferências. Movimentações são adicionadas ao histórico e não são usadas para recalcular automaticamente a custódia. Reimportações reconhecem os registros já conhecidos. Contratos e títulos distintos são preservados; uma inconsistência que possa duplicar patrimônio exige revisão.

## Valores ausentes e rentabilidade

Uma posição sem avaliação não vale zero. O total pode ficar parcial até que haja valores suficientes. O custo de aquisição é usado quando informado. A variação entre extratos inclui aportes e retiradas e não representa, por si só, rentabilidade. O aplicativo não calcula impostos. O custo médio ponderado usa compras, vendas e conciliações confirmadas; histórico incompleto pode impedir o cálculo. Em Família, cada titular tem seu próprio custo médio.

## Indicadores e cotações

Os indicadores mostram fonte e data. A conexão com a internet, a periodicidade da fonte e os limites do serviço podem afetar a atualização. Use o gesto de puxar para atualizar na tela Mercado.

Algumas consultas de ações e FIIs precisam de uma chave pessoal e de acesso compatível na brapi. Os símbolos de teste liberados pelo provedor e os indicadores públicos podem ser consultados sem uma conta do iNVEST. As condições de terceiros podem mudar; confira os avisos do próprio aplicativo e do serviço.

## Backup e troca de dispositivo

Em Ajustes, prepare um backup e compartilhe-o com um destino escolhido por você. Para recuperar os registros, use “Restaurar backup” e confira a substituição da carteira atual. Guarde o arquivo com segurança: ele contém informações financeiras. Backups do sistema dependem das opções do seu iPhone ou iPad.

## Demonstração, planos e lembrete

“Explorar com dados fictícios” permite conhecer as telas sem importar documentos. A demonstração é identificada no aplicativo e não sobrescreve sua carteira salva. Operações planejadas são registros de acompanhamento; o iNVEST não envia ordens à corretora. O lembrete do Radar convida a abrir o aplicativo e pode ser desativado em Ajustes.

## Privacidade

Leia a [política de privacidade do iNVEST](https://github.com/geraldobenedito/iNVEST/blob/master/PRIVACY.md). A importação é processada no dispositivo e o aplicativo não pede sua senha da B3.

## Família e sincronização

Em Perfil e ajustes → Família, confira os registros, informe seu nome e aceite o compartilhamento antes de ativar. Cada adulto precisa da própria conta iCloud disponível no aparelho. O responsável usa o compartilhamento nativo da Apple para convidar. Abra o convite no aparelho convidado e confirme se deseja incorporar os registros individuais. O plano local não substitui as metas da família.

Use o seletor acima das abas para alternar Família, Minha visão ou outro integrante. Todos os adultos podem gerir as finanças; somente o responsável administra convites. Na importação, escolha o titular do extrato. Posições correspondentes desse titular são atualizadas depois da revisão. Posições conjuntas exigem revisão na visão Família. As demais pessoas, imóveis, dívidas e rendas manuais são preservados. Para corrigir um titular importado, desfaça o lote e importe novamente com o titular correto.

“Pendente” significa salvo no aparelho, ainda sem confirmação de envio. “Conflito” pede que você compare as versões. Não apague o app enquanto houver alterações pendentes. Se a conta iCloud mudar, o espaço anterior será bloqueado até a identidade ser verificada. A abertura offline após reiniciar depende de o sistema conseguir confirmar a mesma identidade iCloud.

Ao sair, a recuperação contém somente seus registros e suas participações. Se o acesso for removido antes de uma atualização, a cópia pode estar desatualizada: confira sua data. Em Família, “Buscar cópias privadas no iCloud” permite procurar a última cópia disponível após reinstalar. Rascunhos ainda não enviados são locais e não acompanham uma reinstalação.

Para transferir administração, sincronize os aparelhos e escolha outro adulto em Família → Transferir administração. A carteira anterior fica pausada; o novo responsável conclui no próprio iCloud e envia novos convites. Participações e dívidas não mudam juridicamente. O compartilhamento anterior não é apagado automaticamente.

Em Família, “Preparar meu backup individual” exporta sua participação em um arquivo restaurável no modo individual. “Preparar arquivo completo da família” guarda todos os registros para conferência; ele não substitui automaticamente um compartilhamento iCloud. O backup individual não leva as metas familiares.

O caixa livre é informado por titular em “Metas de alocação e caixa”. Confirme zero quando não houver saldo. O agregado familiar fica desconhecido enquanto faltar a confirmação de qualquer integrante ativo. Em “Exportar carteira anterior à família”, você pode guardar a cópia local da carteira que existia antes da ativação. Ela não recebe as atualizações compartilhadas posteriores.

## Início, plano e recebimentos

O Início mostra patrimônio líquido (incluindo caixa confirmado), meta de renda e próximos passos. Selecione as finalidades dos ativos em Patrimônio para distinguir renda distribuída, acumulação e uso pessoal. A projeção considera capital financeiro selecionado e rendas recorrentes; não pressupõe vender seu imóvel.

Em Plano, configure e confirme as premissas. O resultado aparece no Início. Compare cenários sem modificar o plano e use “Adotar cenário” somente quando quiser guardar as mudanças. Na família, a meta é conjunta mesmo quando o patrimônio está filtrado por integrante.

Em Renda, abra o ano, escolha o mês e toque no registro. Confira natureza e vínculo: salários e devoluções de principal não são renda passiva. Confirme a cobertura dos extratos por período e titular para calcular taxas sobre a base produtiva atual. Meses sem arquivos não são automaticamente renda zero. Alterações na base podem exigir nova confirmação.

Registre aportes como dinheiro novo confirmado em Plano → Aportes e retiradas. Compras, vendas, reinvestimentos e transferências entre integrantes não são aportes familiares. Esse controle não adiciona o valor novamente ao patrimônio.

O erro de TestFlight “Cannot create new type FamilyRoot in production schema” foi corrigido pela publicação do esquema CloudKit em Production em 25/11/2026. Tente novamente “Ativar família com iCloud”, com a conta iCloud conectada. Não é necessário apagar sua carteira ou reinstalar o app para essa correção do servidor.

Para formatos UBS e XP, consulte o [guia de importação](docs/importacao-corretoras.md).

## Renda recorrente e configuração do plano — build 214

No Início, a renda recorrente combina a média mensal dos proventos dos 12 meses completos anteriores com aluguéis mensais informados e outras rendas passivas recorrentes. O período e a origem ficam nos detalhes. Valores parciais exigem conferência da cobertura e classificação. A estimativa não cria recebimentos: o extrato em Renda continua mostrando o que foi registrado como recebido ou previsto.

Ao cadastrar um imóvel, informe o aluguel mensal do imóvel inteiro e sua participação. Se houver um lançamento recorrente vinculado, o aplicativo usa esse lançamento em lugar do contrato. Confira o prazo e o titular desse lançamento. Custos do investimento são separados das despesas do padrão de vida. Os percentuais de renda usam somente o valor bruto dos bens que distribuem renda; não são rentabilidade total.

Em Plano → editar → Renda desejada, Calcular renda desejada abre perguntas sobre casa, transporte, saúde, dependentes e viagens. Informe custos mensais ou anuais; os anuais são divididos por 12. Somente a ação Usar esta renda desejada aplica o total. Dependentes auxiliam essa escolha e não geram um custo adicional na projeção. O detalhamento fica na aba Renda desejada. As hipóteses explicadas continuam exigindo sua confirmação.

Para bens adquiridos em conjunto, confira as participações na família. O bem aparece uma vez no total e proporcionalmente na visão individual. Recebimentos e movimentos mantêm titularidade própria. Na importação sobre uma posição conjunta, só confirme valor integral se o extrato realmente trouxer o total do bem.

Atualize os dois aparelhos para 2.0 (214). Movimentações B3 antigas podem ser reimportadas para reconhecer cupons e juros com o classificador atualizado, sem duplicar os movimentos já identificados. A distribuição deste build e o reteste entre duas contas físicas permanecem pendentes nesta etapa.

## Revisar importações por grupo — build 215

Novos investimentos e atualizações reconhecidas já vêm selecionados. Abra um grupo apenas se quiser conferir os detalhes ou mudar sua seleção. Não é necessário vincular cada posição manualmente. Casos realmente ambíguos ficam fora da importação; os demais podem ser confirmados normalmente.

Ausentes no extrato são sugestões para conferir, e continuam no patrimônio por padrão. Ative Remover ausentes desta conta somente quando o arquivo traz a posição completa para o escopo comparado. O aplicativo preserva outras contas e instituições e não remove bens conjuntos por essa ação na visão individual. A remoção pode ser desfeita pelo histórico, desde que os mesmos registros não tenham recebido alterações posteriores conflitantes.

A revisão é refeita quando você troca o titular ou recebe alterações na carteira. Se isso acontecer durante a confirmação, confira os grupos atualizados e tente novamente. As correspondências de outra pessoa não são reaproveitadas.

## Tipos de bens e gráficos — build 216

Em Bens e renda, alterne Patrimônio e Renda mensal para comparar os tipos. FIIs e imóveis físicos aparecem separados. Toque em um tipo no gráfico ou na legenda para filtrar os detalhes; use Mostrar todos para voltar. Os grupos são expansíveis e mantêm avaliações, origem da renda e participações familiares.

O resumo e os gráficos comparam todos os tipos da finalidade/titularidade selecionada; o filtro de tipo afeta a lista abaixo. Patrimônio é valor bruto antes das dívidas. Renda mensal é estimativa bruta antes dos custos, não rentabilidade total. Grupos sem dados mostram Sem avaliação, Sem estimativa ou A conferir; não são preenchidos automaticamente com zero. Ao ocultar seus valores, os gráficos também são ocultados.

## Envio pendente no iCloud — build 217

O build 217 corrige o envio de carteiras grandes em lotes menores e permite retomar blocos já gravados após uma interrupção. Em Família, Sincronizar agora mostra o progresso; alterações só deixam de ficar pendentes após a confirmação completa do iCloud. Se o serviço pedir uma pausa, o app informa o horário da próxima tentativa e impede reenvios antes do prazo.

Em caso de falha, abra Detalhes para suporte e compartilhe o diagnóstico pelo destino que você escolher. Ele contém códigos técnicos e contadores, sem saldos ou conteúdo dos registros. FAM-108 significa ausência de confirmação de algum bloco; FAM-109 indica conteúdo diferente do esperado. Códigos CK identificam a resposta do iCloud. Não apague o aplicativo enquanto houver alterações pendentes. Esta correção não exige uma nova família ou restauração da carteira.
