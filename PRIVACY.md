# Política de privacidade do iNVEST

Atualizada em 25 de novembro de 2026. Aplicável ao iNVEST 2.0 para iPhone e iPad, desenvolvido por Geraldo da Penha Benedito Junior.

## Carteira e arquivos no dispositivo

A carteira, as posições, as movimentações importadas, os planos, as metas e as preferências ficam no dispositivo. A leitura dos extratos Excel e CSV da B3 é realizada localmente. O iNVEST não solicita sua senha da B3 e não envia o arquivo do extrato ou os valores e quantidades da carteira a um servidor do desenvolvedor.

Não há criação de conta do iNVEST, publicidade ou SDK de análise de comportamento nesta versão. O desenvolvedor não opera um banco de dados remoto de carteiras de usuários.

## Consultas a serviços externos

O aplicativo consulta dados de mercado no Banco Central do Brasil, na AwesomeAPI e na brapi. Essas consultas usam a rede e os serviços recebem metadados normais de conexão, como endereço IP. Consultas de ativos enviam seus códigos de negociação à brapi, inclusive códigos presentes na carteira ou na lista de acompanhamento. Elas não enviam o valor da carteira nem a quantidade de cada investimento.

Quando você informa uma chave pessoal da brapi, ela é armazenada no Keychain do sistema e enviada ao próprio provedor para autenticar as consultas correspondentes. A disponibilidade, os limites, os registros técnicos de acesso e o tratamento de dados por esses provedores dependem das respectivas condições. Consulte [Banco Central](https://www.bcb.gov.br), [AwesomeAPI](https://docs.awesomeapi.com.br) e [brapi](https://brapi.dev).

O iNVEST não usa identificador de publicidade nem implementa rastreamento publicitário entre aplicativos e sites. A comunicação de rede não deve ser confundida com o envio do extrato: os arquivos financeiros são processados no dispositivo.

## Backup e compartilhamento

Os dados locais podem integrar o backup do dispositivo conforme as opções de iCloud e de backup do sistema escolhidas por você. O iNVEST permite preparar e compartilhar um arquivo de backup. O envio desse arquivo depende de uma ação sua e do destino escolhido na folha de compartilhamento do sistema. Um backup contém informações financeiras; escolha com cuidado onde armazená-lo e com quem compartilhá-lo.

O desenvolvedor não recebe automaticamente os backups e não consegue restaurar uma carteira que exista apenas em um dispositivo ou em um arquivo seu.

## Retenção e exclusão

A carteira permanece no dispositivo até ser substituída por uma importação ou restauração, editada ou apagada por você. Em Ajustes, a ação de apagar os dados remove a carteira atual da versão 2.0. Cópias de backup que você já exportou, backups do sistema e o banco legado preservado de uma versão antiga não são apagados por essa ação.

A chave pessoal da brapi é gerenciada separadamente no Keychain. Para removê-la, apague o conteúdo do campo da chave em Ajustes e toque em “Guardar chave com segurança”. O cache local de indicadores públicos pode ser renovado pelas consultas do aplicativo.

## Notificações e links

O lembrete diário do Radar usa notificações locais, quando autorizado por você. Ele não usa um serviço de mensagens do desenvolvedor e não representa pesquisa de mercado executada em segundo plano. Você pode desativá-lo no aplicativo ou nos Ajustes do sistema.

Links externos e serviços escolhidos no compartilhamento têm suas próprias políticas. A Apple também pode tratar informações do dispositivo, da App Store ou de diagnósticos conforme os ajustes e as políticas da própria Apple.

## Suporte e solicitações de privacidade

Use a [página de suporte do iNVEST](https://github.com/geraldobenedito/iNVEST/blob/master/SUPPORT.md) para entrar em contato. Se abrir uma solicitação em um canal público, não inclua extratos, senhas, chaves de API, documentos ou valores que identifiquem sua situação financeira. Informações que você enviar voluntariamente para suporte serão utilizadas para entender e responder à solicitação; o canal de comunicação também é regido pelas políticas da plataforma utilizada.

Como a carteira é local, operações de acesso, correção, exportação e exclusão desses registros são realizadas no próprio aplicativo e nos seus backups. O desenvolvedor não tem uma cópia remota da sua carteira para consultar ou apagar.

## Atualizações desta política

Mudanças relevantes nas práticas do aplicativo serão refletidas nesta página, com atualização da data acima. Esta política descreve a versão 2.0 e não presume recursos de conexão automática à B3, negociação ou análise por inteligência artificial que não estão implementados.
