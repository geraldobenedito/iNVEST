# iNVEST Anual na App Store

O app é gratuito para baixar. A oferta introdutória da Apple dá um mês de calendário grátis a contas elegíveis após a confirmação da assinatura. No fim da oferta, a Apple cobra o preço anual e renova a assinatura anualmente até o cancelamento. O app exibe o preço localizado fornecido pelo StoreKit.

## Cadastro no App Store Connect

| Campo | Valor |
| --- | --- |
| Grupo de assinaturas | iNVEST |
| Nome de referência e nome em português (Brasil) | iNVEST Anual |
| ID do produto | `xiz.iNVEST.annual` |
| Tipo e período | Assinatura autorrenovável de 1 ano |
| Preço no Brasil | R$ 59,90 |
| Oferta introdutória | Teste grátis de 1 mês |
| Descrição em português (Brasil) | Acesso ao patrimônio, plano de renda, simulador e Radar. |

Confira o contrato de apps pagos e os territórios de distribuição. Cadastre o preço e a oferta para as lojas em que a versão com assinatura será distribuída. Adicione a captura da tela de assinatura às informações de revisão do produto e envie a primeira assinatura para revisão junto com a versão do app. [Cadastro](https://developer.apple.com/help/app-store-connect/manage-subscriptions/offer-auto-renewable-subscriptions/) · [Ofertas introdutórias](https://developer.apple.com/help/app-store-connect/manage-subscriptions/set-up-introductory-offers-for-auto-renewable-subscriptions) · [Envio para revisão](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-in-app-purchase)

O acesso ao modo Família usa a conta iCloud. O acesso completo ao app usa a assinatura verificada na Conta Apple da App Store. A assinatura segue a conta compradora e está configurada localmente sem o Compartilhamento Familiar de compras da Apple.

## Validação

O esquema Debug carrega a configuração local em `config/storekit/iNVEST.storekit`. O teste de interface `SubscriptionTests` usa o StoreKit Test com transações simuladas. Após cadastrar o produto no App Store Connect, teste o catálogo e a compra com uma conta Sandbox. Localmente, o modo de consulta e exportação continua acessível sem assinatura. [Testes StoreKit](https://developer.apple.com/documentation/xcode/setting-up-storekit-testing-in-xcode)

A tela aponta para a [política de privacidade do iNVEST](https://invest-patrimonio-renda.geraldobenedito.chatgpt.site/privacidade/) e para os [termos padrão da App Store](https://www.apple.com/legal/internet-services/itunes/dev/stdeula/).
