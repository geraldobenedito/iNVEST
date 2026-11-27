# Família no iNVEST 2.0

Implementação nativa em SwiftUI/iOS 17+, sem Azure ou servidor de autenticação do iNVEST. Container e esquemas Development e Production estão configurados na Apple. Em 25/11/2026 o esquema foi publicado e verificado em Production para corrigir a criação de família no TestFlight. A homologação física entre duas contas permanece pendente.

## Modelo e experiência

- Uma família por instalação/conta ativa; até seis adultos registrados. Dependentes não precisam de login.
- Todos os adultos gerem todos os registros financeiros e metas. Principal administra apenas o compartilhamento; sua conta não define a propriedade econômica.
- Seletor Família/Minha visão/integrante. Entradas B3 exigem titular e usam identidade/deduplicação por pessoa. Preço médio e conciliações são apurados por titular. A importação B3/XP/UBS concilia posições dentro do titular selecionado, atualiza correspondências revisadas e mantém posições ausentes; outras pessoas, imóveis, dívidas e rendas manuais permanecem. Correspondências com posições conjuntas exigem revisão na visão Família.
- Imóvel único e participações explícitas; as participações da família são aplicadas sobre o percentual já declarado do imóvel inteiro. Dívidas, receitas e custos têm divisões próprias. Não há suposição de regime de casamento nem divisão automática de 50/50.
- Meta e dependentes são da família. Cada adulto informa nascimento, idade de realização, horizonte, aporte e suporte ativo às despesas. O simulador respeita as diferentes datas. Desativar a participação de um adulto no plano também retira seu capital e sua renda da projeção, preservando os totais familiares de patrimônio. O caixa é confirmado por titular. O agregado fica desconhecido enquanto qualquer adulto ativo não confirmar seu saldo, inclusive zero. No build 207, o caixa confirmado integra o patrimônio líquido e só participa do capital do plano quando selecionado. “Capital necessário na data” não desconta aportes futuros; o progresso usa somente o capital financeiro já construído. “Aporte adicional” é reforço além dos aportes configurados, até a última realização. Veja `jornada-renda-207.md`. Não é previsão nem cálculo fiscal.
- Na evolução familiar só são exibidas bases do mesmo dia com cobertura de todos os titulares que possuem investimentos. Snapshots de dias diferentes não são somados como se fossem um patrimônio familiar contemporâneo.
- Desfazer lote é uma operação nova e atômica. Retém eventos observados por outro lote; bloqueia reversão de registros editados depois ou usados em conciliações de custo.

## Persistência e protocolo

`FamilyLedger` normaliza registros com identidades estáveis. Cada perfil adulto é um registro independente: convites simultâneos e edições em perfis diferentes não substituem a lista inteira de integrantes. A ativação renomeia os identificadores da carteira individual no namespace do titular, mantendo a deduplicação dos arquivos já importados e os vínculos das conciliações. O original individual permanece preservado em um arquivo local separado, disponível por “Exportar carteira anterior à família”. Mesmo se o armazenamento falhar ao sair, o cache compartilhado deixa de ser exibido e a sessão mostra apenas a recuperação individual. Titularidade é um registro independente; mudanças sem relação podem se combinar. Mudanças no mesmo registro produzem conflito, sem sobrescrita silenciosa. A confirmação de usar a versão local cria uma revisão baseada na versão recebida. Nome e data da operação são acompanhados da identidade imutável do criador do registro CloudKit na leitura. A imutabilidade dos commits é uma regra do cliente; o compartilhamento nativo de leitura/escrita não é um livro contábil com proteção contra adulteração por participantes autorizados.

`FamilyDatabase` usa SQLite/WAL e uma transação para carteira+outbox. O namespace contém identidade iCloud, família, dono e nome da zona. Trocar de conta não reutiliza outro espaço. A fila é relida depois de cada await de rede para preservar edições feitas durante a sincronização.

CloudKit container: `iCloud.xiz.iNVEST`. Zonas familiares customizadas no private do responsável, acessadas no shared dos convidados. A raiz é compartilhada com `CKShare` e `publicPermission = .none`. Recebimento por dois `CKSyncEngine` (private/shared), estado serializado e notificações silenciosas. Envio explícito da outbox: chunks de 180 KB em lotes, hash SHA-256, manifesto que o protocolo nunca regrava e atualização atômica da raiz com `.ifServerRecordUnchanged`. Um manifesto incompleto não é materializado. Chunks de uma tentativa que falhe antes de publicar o manifesto podem ficar órfãos na zona; são removidos com a zona no encerramento. O histórico de commits é mantido para sincronização e reversão; não há compactação automática nesta versão.

Tipos de registro e campos:

| Tipo | Campo customizado | Uso |
| --- | --- | --- |
| `FamilyRoot` | `payload` Encrypted Bytes | Cabeçalho, revisão, commit atual, estado/pointer da migração |
| `FamilyCommit` | `payload` Encrypted Bytes | Manifesto; `parent` aponta à raiz |
| `FamilyPayload` | `payload` Encrypted Bytes | Chunk; `parent` aponta à raiz familiar quando compartilhado |
| `IndividualRecovery` | `payload` Encrypted Bytes | Manifesto da cópia individual na zona privada `IndividualRecovery` |

Os campos são gravados em `CKRecord.encryptedValues`; não têm índices. As referências/identidades e metadados técnicos não são cifrados por esse payload. Nenhum dado é gravado no public database. Não há token CKWeb/API no aplicativo.

A cópia individual privada é baseada no cursor REMOTO confirmado, sem plano familiar ou registros dos demais. Chunks antigos da cópia privada são apagados somente após salvar o novo manifesto. Se o compartilhamento for encerrado, apenas erros de acesso à raiz ou exclusão da zona reconhecida pelo engine desconectam; erro em chunk/cópia privada não é interpretado como remoção da família. Rascunhos próprios pendentes ficam separados localmente, com aviso de não enviados. Exportações já feitas não podem ser revogadas.

Na abertura offline após reiniciar, a identidade só é reutilizada se o token de identidade fornecido pelo sistema corresponder ao verificado anteriormente. Sem essa prova, o app solicita conexão, preservando o cache. Remoção de acesso de um aparelho offline será conhecida apenas na próxima conexão.

## Transferência de responsável

1. Responsável sincroniza e escolhe adulto que já aceitou o compartilhamento.
2. Raiz anterior é congelada por CAS. Outros participantes passam a leitura; o destino permanece autorizado para concluir a migração. O principal anterior continua proprietário técnico, mas o aplicativo bloqueia novos commits financeiros.
3. Destino copia a revisão confirmada para nova zona private e passa a principal no metadata. Checkpoint local, identificado por uma tentativa única de transferência, permite retomar sem recriar a zona. Uma nova tentativa após cancelamento não reutiliza uma cópia antiga. O responsável original pode cancelar antes da publicação do novo convite; gravações concorrentes são resolvidas por CAS.
4. Novo CKShare é criado e sua URL publicada na raiz anterior. A sessão nova e as pendências são persistidas de forma durável. Pendências antigas mantêm seus valores originais e podem exigir resolução de conflitos.
5. Novo responsável envia novos convites; os demais aceitam a mesma família no novo compartilhamento. Fila local antiga é transportada, sem descarte silencioso.

A criação, a entrada e a troca de espaço bloqueiam temporariamente as edições para impedir gravações na carteira errada durante a transição. A sincronização comum permanece editável. A migração entre zonas não é uma transação distribuída. A cópia anterior permanece congelada, sem limpeza automática. Depois de aceitar o novo compartilhamento, o antigo responsável pode usar “Encerrar cópia anterior”. O app confere a aceitação dos integrantes ativos no CKShare atual antes de excluir a zona anterior. Não há transferência jurídica ou automática de dívida/participação. Não existe prazo artificial de expiração de convite; gestão e revogação são nativas da Apple.

## Configuração Apple necessária

Bundle: `xiz.iNVEST`, team confirmado no perfil local: `G5V2U9XERF`. Em 25/11/2026, a primeira tentativa de assinatura detectou que o perfil disponível não continha o container. O container exclusivo `iCloud.xiz.iNVEST` foi criado e associado ao App ID pelo portal Apple. iCloud/CloudKit e Push Notifications estão habilitados. O perfil foi regenerado e o build de desenvolvimento assinado passou. Os quatro tipos acima foram criados em Development com `payload` Encrypted Bytes, conferidos no console e exportados em `config/cloudkit/development.ckdb`. O `cktool` não tem management token; a configuração foi feita pelo console autenticado. Production foi publicado e conferido em 25/11/2026; esses resultados não substituem os testes físicos.

1. Concluído: container e associação no App ID existente, CloudKit e Push Notifications; nenhum novo app na App Store.
2. Concluído: assinatura de desenvolvimento com o container. Para distribuição, conferir `com.apple.developer.icloud-container-environment = Production` e `aps-environment = production` no binário exportado. O archive é preparado sem assinatura; o desenvolvimento assinado usa Development. O exportador da App Store deve aplicar os entitlements de distribuição.
3. Os quatro tipos estão em Development e Production. Executar criação/importação/convite/recuperação no TestFlight para validar os metadados de compartilhamento e operações reais.
4. Testar os fluxos abaixo em dois dispositivos físicos com contas iCloud distintas, primeiro Development e depois TestFlight/Production. O compartilhamento usa as contas iCloud dos dispositivos, não a conta de login da App Store.

Apple: [campos criptografados e promoção do esquema](https://developer.apple.com/documentation/cloudkit/encrypting-user-data), [compartilhamento](https://developer.apple.com/documentation/cloudkit/shared-records), [convites no SwiftUI](https://developer.apple.com/documentation/coredata/accepting-share-invitations-in-a-swiftui-app).

## Matriz de homologação externa — pendente

| Cenário | Resultado exigido |
| --- | --- |
| Convite frio/quente, conta indisponível | Abre no app correto; consentimento; solo preservado se falhar |
| Duas contas e até seis adultos | Visões concordam; dados e preço médio não se misturam; admissão adicional rejeitada pelo app |
| Offline, encerramento e retorno | Fila durável; envio ao reconectar; mudança de identidade não abre cache anterior |
| Alterações simultâneas | Independentes combinam; mesmo registro exige comparação; edições durante envio não somem |
| Importação grande/interrupção entre chunks | Sem carteira parcial; retry não duplica lote |
| Quota, erro de recovery e chunk ausente | Sem indicação falsa de envio/cópia e sem interpretar erro como saída |
| Revogação de convidado e encerramento | Só próprios registros recuperados, com data; demais deixam totais; rascunhos próprios rotulados |
| Reinstalação | Busca privada permite restaurar cópia; sem alegar rascunhos locais reinstalados |
| Transferência/interrupção/reconvite | Checkpoint retoma; novos convites; pendências preservadas; zona antiga pausada |
| Texto ampliado/iPhone/iPad | Ações alcançáveis; indicação textual do estado e titular |

Limite de seis é validado na admissão e metadata do app. O gerenciador nativo de compartilhamento não oferece um limite de participantes configurável para seis; o responsável deve revogar convites excedentes. Nenhum convite concedido deve ser tratado como sem acesso enquanto a Apple o mantiver autorizado.

## Atualização de produção — 25/11/2026

Publicação concluída no CloudKit Console, com confirmação “Changes Deployed”. Em Production foram conferidos FamilyRoot, FamilyCommit, FamilyPayload e IndividualRecovery, incluindo payload Encrypted Bytes. Não foram criados registros financeiros pessoais. O erro “Cannot create new type FamilyRoot in production schema” decorreu da ausência desse deploy. O teste com duas contas reais ainda precisa ser executado; testes de interface usam dados fictícios e não comprovam sincronização entre contas.

## Compartilhamento nativo — esquema concluído

Em 25/11/2026, cloudkit.share foi gerado por uma execução nativa no iPhone em Development, publicado e conferido em Production. Uma gravação sintética de CKShare privado em Production foi bem-sucedida. Esse tipo é requisito adicional aos quatro tipos próprios da aplicação para criar convites. A aceitação por uma segunda conta continua pendente.


## Aceitação e sincronização — build 213

Em 26/11/2026 foram corrigidos o estado de admissão, a retomada de convites e a confirmação da fila. O convidado só é apresentado como confirmado após constar da revisão remota validada. Um erro posterior não exige sair da família; o mesmo convite ou a ação Concluir entrada retoma a operação. A fila só perde uma operação após leitura confirmada do commit, com cursor e fila persistidos atomicamente. Recibos sobrevivem a reinícios e a revisões remotas posteriores. Cursor legado é validado desde a origem uma vez. Cópia privada pendente é distinta de dados financeiros já sincronizados.

O build 211 não conhece os campos de importação de corretoras do 212; a validação exata do protocolo pode rejeitar essas atualizações. Ambos os participantes devem atualizar para o build 213. O schema CloudKit permanece o mesmo; estas correções não recriam a família, não removem participantes e não reatribuem bens. Uma visão individual sem patrimônio atribuído pode ser zero enquanto a visão familiar contém os bens dos demais titulares.

Foram aprovados 122 testes do núcleo e 5 de interface. O novo build ainda precisa de distribuição e validação entre as duas contas físicas; testes locais não substituem essa etapa.

## Bens conjuntos e orçamento — build 214

O build 214 permite participações econômicas conjuntas também em posições financeiras. Importações continuam com titular de origem e exigem confirmação explícita de valor integral ao atualizar uma posição conjunta; movimentos fiscais e recebimentos têm atribuições independentes. Os bens aparecem uma vez na visão familiar e proporcionalmente na individual. A renda desejada permanece familiar; despesas e dependentes são auxiliares opcionais para escolher seu total, sem acréscimo futuro automático.

Use a versão mais recente do iNVEST nos dois aparelhos. Os novos campos opcionais do orçamento e os metadados já introduzidos pelas corretoras precisam ser preservados pelo protocolo exato de leitura. O schema CloudKit permanece o mesmo. Consulte [comportamento atual](renda-patrimonio-build-214.md). Distribuição e validação física continuam pendentes.

## Transporte de blocos — build 217

O envio passa a respeitar um orçamento por tamanho, além da quantidade: no máximo quatro chunks de 180 KB por requisição, com estimativa conservadora abaixo de 1,2 MB. Lotes recusados por limite são divididos novamente. Os IDs de staging são estáveis por operação/hash; reenvios verificam o conteúdo existente, sem sobrescrever um bloco divergente. Falhas parciais, resposta perdida e reinício não confirmam nem removem a operação da fila antes do replay do commit.

Há progresso, retry limitado com respeito ao prazo do iCloud e diagnóstico compartilhável sem conteúdo financeiro. O snapshot privado da mesma revisão é reaproveitado para evitar reupload desnecessário. O protocolo remoto e os tipos CloudKit permanecem os mesmos; não é necessário recriar a família. Foram aprovados 166 testes de núcleo e 5 de interface; o reteste físico continua pendente.
