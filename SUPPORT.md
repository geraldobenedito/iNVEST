# Suporte do iNVEST

O iNVEST 2.0 ajuda a organizar investimentos, importar extratos da B3 e acompanhar patrimônio, proventos e estratégia no iPhone e no iPad.

## Como pedir ajuda

[Abra uma solicitação no repositório oficial do iNVEST](https://github.com/geraldobenedito/iNVEST/issues/new). Informe a versão e o build mostrados em Ajustes, seu modelo de dispositivo, a versão do sistema e os passos para reproduzir o problema. Não publique extratos, saldos, documentos, senhas ou chaves de API. Se enviar uma captura, oculte os dados pessoais e financeiros.

## Importar um extrato da B3

Na Área do Investidor da B3, exporte o relatório de posição ou movimentação para Excel (.xlsx). No iNVEST, toque em “Importar B3”, confira a data-base, escolha o arquivo e revise os registros antes de confirmar. CSV também é aceito. Arquivos PDF e Excel antigo (.xls) precisam ser exportados novamente em um formato compatível.

A posição substitui o retrato atual da carteira após confirmação. Movimentações são adicionadas ao histórico e não são usadas para recalcular automaticamente a custódia. Reimportações reconhecem os registros já conhecidos. Contratos e títulos distintos são preservados; uma inconsistência que possa duplicar patrimônio exige revisão.

## Valores ausentes e rentabilidade

Uma posição sem avaliação não vale zero. O total pode ficar parcial até que haja valores suficientes. O custo de aquisição é usado quando informado. A variação entre extratos inclui aportes e retiradas e não representa, por si só, rentabilidade. O aplicativo não calcula impostos ou preço médio fiscal.

## Indicadores e cotações

Os indicadores mostram fonte e data. A conexão com a internet, a periodicidade da fonte e os limites do serviço podem afetar a atualização. Use o gesto de puxar para atualizar na tela Mercado.

Algumas consultas de ações e FIIs precisam de uma chave pessoal e de acesso compatível na brapi. Os símbolos de teste liberados pelo provedor e os indicadores públicos podem ser consultados sem uma conta do iNVEST. As condições de terceiros podem mudar; confira os avisos do próprio aplicativo e do serviço.

## Backup e troca de dispositivo

Em Ajustes, prepare um backup e compartilhe-o com um destino escolhido por você. Para recuperar os registros, use “Restaurar backup” e confira a substituição da carteira atual. Guarde o arquivo com segurança: ele contém informações financeiras. Backups do sistema dependem das opções do seu iPhone ou iPad.

## Demonstração, planos e lembrete

“Explorar com dados fictícios” permite conhecer as telas sem importar documentos. A demonstração é identificada no aplicativo e não sobrescreve sua carteira salva. Operações planejadas são registros de acompanhamento; o iNVEST não envia ordens à corretora. O lembrete do Radar convida a abrir o aplicativo e pode ser desativado em Ajustes.

## Privacidade

Leia a [política de privacidade do iNVEST](https://github.com/geraldobenedito/iNVEST/blob/master/PRIVACY.md). A importação é processada no dispositivo e o aplicativo não pede sua senha da B3.
