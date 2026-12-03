# Armazenamento e desempenho no iNVEST 2.1 (0)

O SQLite continua adequado para a carteira compartilhada e para a fila offline. Ele confirma carteira e operações pendentes na mesma transação local. A carteira individual continua em um documento JSON gravado atomicamente. A abertura carrega esse documento em memória e as telas calculam suas visões sobre os dados carregados. O CloudKit replica as revisões familiares e armazena as cópias privadas.

## Consultas locais

| Operação | Plano de execução e decisão |
| --- | --- |
| Ler registro por espaço e chave | Busca pelo índice da chave primária `(workspace, key)`. O resultado inclui o documento solicitado. |
| Gravar carteira, cursor ou fila | Atualização pela chave primária. SQLite mantém WAL e `synchronous=FULL`. Gravações agrupadas conservam a transação e o rollback, inclusive durante transferências. |
| Apagar registro ou espaço | Busca pela chave primária inteira ou pelo prefixo `workspace`. Os demais espaços permanecem independentes. |
| Contar operações pendentes | Busca no índice parcial de cobertura `cache_outbox_count`. O SQLite lê a contagem sem transferir o conteúdo da fila para o Swift. O campo novo é opcional. Bancos antigos abrem no mesmo arquivo, e uma gravação pelo formato anterior aciona a leitura compatível da fila completa. |
| Migrar compras do Xamarin | Agrupa a última cotação por código uma vez e localiza o preço pela chave primária. A conexão é somente leitura e mantém compras sem cotação. |

Índices de ticker, titular e data só seriam úteis em um modelo que consultasse esses campos por SQL. Hoje as telas filtram a carteira em memória e a tabela SQLite tem documentos por chave. Na carteira individual, o JSON interno agora é compacto. A rotina de exportação continua produzindo o backup no formato anterior. [Planejador de consultas do SQLite](https://www.sqlite.org/queryplanner.html).

## Consultas CloudKit

- Raiz, manifesto e blocos compartilhados são buscados por identificador. O app mantém a confirmação de revisão, a validação do hash e a ordem dos blocos. Uma revisão já validada e exibida, com fila vazia, dispensa nova gravação da mesma carteira.
- A busca de cópias privadas percorre as alterações da zona solicitando os campos de sistema. Depois baixa os manifestos e os blocos referenciados, em lotes, e valida cada conteúdo antes de exibi-lo. [Consulta de alterações por zona](https://developer.apple.com/documentation/cloudkit/ckdatabase/recordzonechanges%28inzonewith%3Asince%3Adesiredkeys%3Aresultslimit%3A%29).
- Os esquemas versionados de Development e Production usam `payload` criptografado. O cliente busca por ID ou por alterações da zona. O CloudKit não oferece índices sobre campos criptografados. [Campos criptografados do CloudKit](https://developer.apple.com/documentation/cloudkit/ckrecord/encryptedvalues).

## Medição e limites

Medição local com dados sintéticos. Os tempos são medianas no Mac. A contagem usa os métodos Swift de produção, incluindo preparação do SQL e decodificação no caminho antigo. A migração mede a consulta e a obtenção das linhas.

| Cenário | Antes | Depois |
| --- | ---: | ---: |
| Contagem de 100 operações em uma fila de 18 MB | 15,70 ms para ler e decodificar a fila | 0,003 ms para ler a contagem |
| Migração de 5 mil compras com 160 mil cotações históricas | 128 ms | 25 ms |

A migração retornou as mesmas linhas na comparação, e `PRAGMA quick_check` retornou `ok` na base sintética. Os testes do núcleo exercitam arquivos antigos, isolamento dos espaços, filas persistidas, gravações no formato anterior e rollback.

A abertura da carteira individual ainda lê e decodifica o documento inteiro. Alterações financeiras ainda regravam esse documento ou o snapshot equivalente no SQLite. A primeira entrada em uma família ainda depende do volume de revisões no iCloud. Esses são os caminhos que crescem com o histórico. A medição sintética não representa a latência de um iPhone ou do CloudKit de produção.
