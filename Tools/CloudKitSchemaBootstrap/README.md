# Gerar o esquema nativo de compartilhamento

Ferramenta de desenvolvimento macOS, separada do aplicativo iOS. Abra Bootstrap.xcodeproj no Xcode, use a equipe G5V2U9XERF, conecte sua conta de desenvolvedor no Xcode e execute no Mac conectado ao iCloud. O perfil precisa autorizar o bundle xiz.iNVEST e o container iCloud.xiz.iNVEST em Development.

A ferramenta usa somente o ambiente **Development**, uma zona própria `invest-schema-sharing-bootstrap` e um registro sintético. Não lê a carteira do iNVEST, não modifica famílias existentes e não convida participantes. O CKShare tem publicPermission none. A criação pelo SDK nativo gera o tipo `cloudkit.share` no esquema Development. O resultado é salvo em `/tmp/invest-sharing-bootstrap-result.json`, sem conta ou URL de convite.

Depois de sucesso, conferir `cloudkit.share` em Development no CloudKit Console, publicar as alterações e conferir o tipo em Production. Não redefinir ambientes nem apagar a família de produção para esse procedimento.

Nesta máquina a primeira compilação foi bloqueada por ausência de conta Xcode e de perfil Mac App Development. O projeto não foi executado, o tipo não foi gerado e nada foi publicado por esta ferramenta nesta etapa.

Referência do suporte Apple: https://developer.apple.com/forums/thread/841618

## Execução iOS concluída

Após conexão do iPhone, a variante isolada em iOS/ foi compilada com o perfil de desenvolvimento já existente. Foi executada primeiro em Development; o tipo foi publicado pelo Console e conferido em Production. Uma execução com entitlement Production também criou CKShare sintético com sucesso. O app normal foi restaurado e os dados locais foram comparados e preservados.

A variante iOS usa o mesmo bundle ID por restrição do perfil disponível; seu uso é temporário e exige cópia prévia dos dados e reinstalação posterior do app normal com ambiente correto. Não substitua a ferramenta pelo app normal de Debug sobre uma sessão de Production: isso abriria a carteira no ambiente errado. O helper não inicializa InvestStore nem lê documentos da carteira. Resultados ficam somente em Library/Caches. Não é um aplicativo de uso diário.
