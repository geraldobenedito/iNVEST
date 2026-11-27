# Política de privacidade do iNVEST

Atualizada em 25 de novembro de 2026. Aplicável ao iNVEST 2.0 para iPhone e iPad, desenvolvido por Geraldo da Penha Benedito Junior.

## Carteira e arquivos no dispositivo

No modo individual, a carteira, as posições, as movimentações importadas, os planos, as metas e as preferências ficam no dispositivo. A leitura dos extratos Excel e CSV da B3, Posição Detalhada da XP e Holdings da UBS (XLS HTML ou XLSX) é realizada localmente. Identificadores de conta para conciliação são armazenados em forma de hash. O iNVEST não solicita sua senha da B3, XP ou UBS e não envia o arquivo do extrato ou os valores e quantidades da carteira a um servidor do desenvolvedor.

Não há criação de conta do iNVEST, publicidade ou SDK de análise de comportamento nesta versão. O desenvolvedor não opera um banco de dados remoto de carteiras de usuários.

## Introdução e respostas iniciais

A introdução pode guardar localmente seu progresso, nome ou apelido opcional e respostas iniciais do plano. Nascimento é solicitado somente quando você escolhe iniciar o plano. O plano inicial mantém as hipóteses sem confirmação até você revisá-las no wizard. Um link de convite colado é consultado no CloudKit da Apple para conferir a família e não é gravado no arquivo da introdução; aceitar o convite requer confirmação separada. A ação de apagar os dados locais também limpa as respostas pessoais dessa introdução, preservando apenas o estado de conclusão.

## Família e iCloud — opcional

Ao criar uma família ou aceitar um convite, os registros financeiros confirmados, nomes escolhidos, identificadores de participantes, datas de nascimento informadas, dependentes, participações, metas familiares, finalidades de ativos, classificações de recebimentos, confirmações de cobertura, aportes e referências de planejamento são enviados ao CloudKit da Apple. Os adultos convidados podem ver e editar os dados financeiros de todos. O responsável administra os convites e hospeda o espaço compartilhado no próprio iCloud. O iNVEST usa a identidade iCloud fornecida pelo sistema, sem senha ou cadastro próprio.

Os campos financeiros usam `CKRecord.encryptedValues`. A proteção é a oferecida pelo CloudKit e pelas configurações de segurança da Apple; o aplicativo não promete uma modalidade adicional de criptografia de ponta a ponta. Identificadores técnicos, relações de compartilhamento e metadados do CloudKit não são ocultados pela criptografia dos campos financeiros.

O arquivo Excel/CSV original, a chave brapi do Keychain e as credenciais da B3 não são incluídos no compartilhamento. Uma cópia individual é gravada no iCloud privado de cada integrante após a sincronização. Ela contém somente sua participação nos registros, sem as metas familiares. A recuperação depende da última cópia disponível e pode estar desatualizada. Rascunhos próprios ainda não enviados são preservados localmente e identificados separadamente. Eles não são apresentados como uma cópia confirmada na nuvem.

Ao sair ou perder acesso, o cache compartilhado deste aplicativo é removido após a confirmação de encerramento, preservando a recuperação individual. Um dispositivo offline só reconhece a remoção ao se conectar. Exportações feitas anteriormente e cópias que outros participantes tenham guardado não podem ser apagadas remotamente. A exclusão do aplicativo não exclui automaticamente registros do iCloud. Use a saída ou o encerramento da família antes de apagar o app, conforme seu objetivo.

A migração de responsável cria outro compartilhamento no iCloud do novo responsável, com novos convites. A cópia anterior fica pausada como referência até ser encerrada pelo antigo responsável. O desenvolvedor não recebe automaticamente os dados privados ou compartilhados e não administra as contas iCloud dos participantes.

## Consultas a serviços externos

O aplicativo consulta dados de mercado no Banco Central do Brasil, na AwesomeAPI e na brapi. Essas consultas usam a rede e os serviços recebem metadados normais de conexão, como endereço IP. Consultas de ativos enviam seus códigos de negociação à brapi, inclusive códigos presentes na carteira ou na lista de acompanhamento. Elas não enviam o valor da carteira nem a quantidade de cada investimento.

Quando você informa uma chave pessoal da brapi, ela é armazenada no Keychain do sistema e enviada ao próprio provedor para autenticar as consultas correspondentes. A disponibilidade, os limites, os registros técnicos de acesso e o tratamento de dados por esses provedores dependem das respectivas condições. Consulte [Banco Central](https://www.bcb.gov.br), [AwesomeAPI](https://docs.awesomeapi.com.br) e [brapi](https://brapi.dev).

O iNVEST não usa identificador de publicidade nem implementa rastreamento publicitário entre aplicativos e sites. A comunicação de rede não deve ser confundida com o envio do extrato: os arquivos financeiros são processados no dispositivo.

## Backup e compartilhamento

Os dados locais podem integrar o backup do dispositivo conforme as opções de iCloud e de backup do sistema escolhidas por você. O iNVEST permite preparar e compartilhar um arquivo de backup. O envio desse arquivo depende de uma ação sua e do destino escolhido na folha de compartilhamento do sistema. Um backup contém informações financeiras; escolha com cuidado onde armazená-lo e com quem compartilhá-lo.

O desenvolvedor não recebe automaticamente os backups e não consegue restaurar uma carteira que exista apenas em um dispositivo ou em um arquivo seu.

## Retenção e exclusão

A carteira permanece no dispositivo até ser atualizada por importações, substituída por uma restauração, editada ou apagada por você. Em Ajustes, a ação de apagar os dados remove a carteira atual da versão 2.0. Cópias de backup que você já exportou, backups do sistema e o banco legado preservado de uma versão antiga não são apagados por essa ação.

A chave pessoal da brapi é gerenciada separadamente no Keychain. Para removê-la, apague o conteúdo do campo da chave em Ajustes e toque em “Guardar chave com segurança”. O cache local de indicadores públicos pode ser renovado pelas consultas do aplicativo.

## Notificações e links

O lembrete diário do Radar usa notificações locais, quando autorizado por você. Ele não usa um serviço de mensagens do desenvolvedor e não representa pesquisa de mercado executada em segundo plano. Você pode desativá-lo no aplicativo ou nos Ajustes do sistema.

Links externos e serviços escolhidos no compartilhamento têm suas próprias políticas. A Apple também pode tratar informações do dispositivo, da App Store ou de diagnósticos conforme os ajustes e as políticas da própria Apple.

## Suporte e solicitações de privacidade

Use a [página de suporte do iNVEST](https://github.com/geraldobenedito/iNVEST/blob/master/SUPPORT.md) para entrar em contato. Se abrir uma solicitação em um canal público, não inclua extratos, senhas, chaves de API, documentos ou valores que identifiquem sua situação financeira. Informações que você enviar voluntariamente para suporte serão utilizadas para entender e responder à solicitação; o canal de comunicação também é regido pelas políticas da plataforma utilizada.

No modo individual, operações de acesso, correção, exportação e exclusão desses registros são realizadas no próprio aplicativo e nos seus backups. O desenvolvedor não tem uma cópia remota da sua carteira para consultar ou apagar.

## Atualizações desta política

Mudanças relevantes nas práticas do aplicativo serão refletidas nesta página, com atualização da data acima. Esta política descreve a versão 2.0 e não presume recursos de conexão automática à B3, negociação ou análise por inteligência artificial que não estão implementados.

## Planejamento familiar, imóveis e dívidas

O iNVEST 2.0 permite guardar nascimento, dependentes, fases de despesas, metas, imóveis, receitas, custos e saldos devedores. Esses registros integram o backup exportado e não são enviados às APIs de mercado. Em Família, os registros confirmados também são compartilhados pelo CloudKit, conforme a seção acima. O histórico de alterações das novas importações acompanha a carteira individual ou familiar e pode conter versões anteriores de registros financeiros para permitir reversão. Apagar somente uma posição não elimina seus registros históricos; apagar os dados da carteira remove o conjunto local, conforme as ressalvas sobre cópias de backup já descritas.

A carteira individual anterior à ativação familiar também pode permanecer em uma cópia local separada, disponível para exportação em Ajustes. Essa cópia não acompanha as alterações da família e pode estar desatualizada. Como outros arquivos locais, pode integrar o backup do dispositivo conforme os ajustes do sistema.
