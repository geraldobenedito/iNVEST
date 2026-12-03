# iNVEST: Pra Viver de Renda

O iNVEST ajuda você a acompanhar quanto do seu patrimônio já gera renda e quanto capital ainda falta para chegar à renda mensal desejada. A versão 2.0 foi reconstruída em SwiftUI para iPhone e iPad, com suporte a iOS 17 ou posterior.

[App Store](https://apps.apple.com/br/app/id934929874) · [Site oficial](https://invest-patrimonio-renda.geraldobenedito.chatgpt.site/) · [Suporte](https://invest-patrimonio-renda.geraldobenedito.chatgpt.site/suporte/) · [Privacidade](https://invest-patrimonio-renda.geraldobenedito.chatgpt.site/privacidade/)

<p>
  <img src="docs/imagens/01-patrimonio.png" alt="Início do iNVEST, com patrimônio líquido e renda recorrente" width="230">
  <img src="docs/imagens/02-renda.png" alt="Aba Renda, com saldo realizado e extrato de recebimentos" width="230">
  <img src="docs/imagens/03-plano.png" alt="Assistente para configurar o plano de renda" width="230">
</p>

*Capturas com dados de demonstração.*

## O que você pode acompanhar

| Área | O que mostra |
| --- | --- |
| **Início** | Patrimônio líquido, renda recorrente estimada, distância até a meta e próximos passos. Mostra quanto do patrimônio está em bens que distribuem renda. |
| **Patrimônio** | Investimentos, imóveis, caixa confirmado e dívidas. Consulte as posições por classe, ativo ou instituição, e compare a evolução histórica com CDI e IPCA quando houver dados suficientes. |
| **Plano** | Defina a renda mensal desejada, o prazo e os aportes. O assistente de orçamento ajuda a estimar sua meta com despesas e dependentes. Compare cenários e acompanhe marcos até o objetivo. |
| **Renda** | Consulte dividendos, rendimentos, aluguéis e custos no extrato mensal e anual. O gráfico abre nos últimos 12 meses e permite alternar para a visão anual. |
| **Radar e Mercado** | Veja sinais da carteira, metas de alocação, vencimentos, indicadores e cotações. Operações planejadas são anotações para acompanhamento. |

### Calendário e simulador de renda

- Em **Renda → Calendário de pagamentos**, confira os próximos meses, as estimativas e os recebimentos conciliados. Cupons, amortizações e resgates têm rótulos próprios.
- Em **Plano → Programar títulos e cupons**, confirme a série e a fonte do valor por título. RendA+ e Educa+ geram 240 ou 60 parcelas a partir da conversão. O bruto pode ser calculado com o valor nominal integral informado e sua data. O valor líquido informado é usado na cobertura da meta.
- Em **Plano → Simular renda futura**, defina capital, data e distribuição. O resultado separa proventos, parcelas e vendas. O assistente apresenta capital e data, distribuição, premissas de renda e resultado em quatro etapas.
- A reserva, a programação de títulos e a simulação são configurações locais por carteira. As posições e os planos familiares continuam usando o armazenamento existente. **Meus dados** permite exportar as configurações locais.

### Aluguéis e renda realizada

Cadastre o imóvel com a finalidade **Aluguel**, informe o valor mensal e a data de início da locação. O contrato pode ter término definido ou prazo indeterminado. Para registrar o pagamento efetivo, use **Renda → Registrar renda ou custo**, marque o lançamento como recebido e vincule-o ao imóvel.

Com **Mostrar aluguéis de imóveis** ligado, o gráfico empilha as demais rendas líquidas em azul, o aluguel estimado em verde-azulado claro e o recebido em verde-azulado escuro. O recebido substitui a estimativa do mesmo imóvel e mês no gráfico. Ao desligar a opção, os dois tipos de aluguel saem das barras. O extrato mantém os recebimentos confirmados. As estimativas do gráfico usam o valor mensal cadastrado por mês de vigência, sem rateio por dia.

### Importar e atualizar a carteira

| Origem | Extrato aceito |
| --- | --- |
| **B3** | Arquivos Excel ou CSV compatíveis de posição, movimentação e negociação. |
| **XP Investimentos** | Posição Detalhada em Excel, incluindo previdência privada. |
| **UBS** | Holdings em XLS no formato HTML ou XLSX compatível, com identificação do ativo e mercado. |

Os arquivos são lidos no dispositivo. A prévia agrupa posições novas, atualizadas, ausentes e casos a conferir. Correspondências seguras são conciliadas por ativo, instituição, conta e titular conforme os dados disponíveis. Ausências só viram remoções mediante confirmação. O histórico permite desfazer lotes quando os registros continuam compatíveis com a reversão. O custo médio ponderado depende da cobertura e da conciliação das movimentações.

O botão **Atualizar cotações** consulta a lista de Mercado. **Atualizar patrimônio com cotações** aplica preços em reais às posições elegíveis usando a quantidade cadastrada. A avaliação aplicada guarda a fonte e a data de referência, preservando o valor do extrato e o custo de aquisição.

### Usar em família

O modo Família é opcional e usa compartilhamento CloudKit com a conta iCloud de cada adulto. O responsável convida até cinco outros adultos. As visões alternam entre o patrimônio individual e familiar, com participações explícitas nos bens conjuntos e uma meta compartilhada. A fila local conserva alterações pendentes e confirma o envio após leitura validada da revisão remota.

## Compilar e testar

É necessário um Mac com Xcode e simulador iOS instalado. O projeto nativo está em `iNVEST2.xcodeproj`, com o scheme compartilhado `iNVEST2`. As dependências são resolvidas pelo Swift Package Manager.

```sh
open iNVEST2.xcodeproj
swift test --package-path Packages/InvestCore
xcrun simctl list devices available
```

Para executar um teste de interface sem exigir assinatura, substitua `IDENTIFICADOR_DO_SIMULADOR` por um identificador da lista:

```sh
xcodebuild -project iNVEST2.xcodeproj -scheme iNVEST2 \
  -destination 'platform=iOS Simulator,id=IDENTIFICADOR_DO_SIMULADOR' \
  -only-testing:iNVEST2UITests/InvestUITests/testHidingRentRemovesConfirmedRentFromBothChartPeriods \
  test CODE_SIGNING_ALLOWED=NO
```

Os testes do núcleo usam dados fictícios. A suíte de interface inclui cenários de integração que consultam provedores reais. Para experimentar o app sem extratos pessoais, use a carteira de demonstração em **Perfil e ajustes**.

Para rodar em aparelho ou validar compartilhamento real, configure uma equipe Apple Developer autorizada e os entitlements de iCloud, CloudKit e notificações. Uma instalação própria precisa de identificador e container aos quais a sua equipe tenha acesso.

## Estrutura do repositório

| Caminho | Conteúdo |
| --- | --- |
| `iNVEST2/` | Interface SwiftUI, navegação, armazenamento e integração com CloudKit. |
| `Packages/InvestCore/` | Modelos, importadores, conciliação, projeções, clientes de mercado e testes. |
| `iNVEST2UITests/` | Testes de interface do app no simulador. |
| `Tools/CloudKitSchemaBootstrap/` | Ferramenta de desenvolvimento para preparar o esquema de compartilhamento. |
| `config/` e `scripts/` | Esquemas, versão, geração do projeto Xcode e recursos de distribuição. |
| `Brand/` | Identidade visual e arquivos mestres do ícone e do logotipo. |
| `iNVEST/`, `Components/`, `AppLoader/` | Código Xamarin histórico, preservado como referência de migração. |

A versão configurada é **2.3**. O número da compilação é definido em [`config/version.json`](config/version.json). Use `python3 scripts/generate_xcode_project.py` para regenerar o projeto ou acrescente `--increment-build` ao concluir um novo conjunto de ajustes.

## Fontes e limites

- **Banco Central (SGS):** Selic, CDI e IPCA. O comparativo de IPCA usa os meses completos publicados no intervalo.
- **AwesomeAPI:** referências de câmbio e Bitcoin.
- **brapi:** cotações e fundamentos. A cobertura depende do ativo e do plano do provedor. A chave pessoal é guardada no Keychain quando configurada.

O iNVEST é uma ferramenta de organização e planejamento. Projeções são ilustrativas e valores sem cobertura suficiente podem aparecer como parciais. A importação B3 é feita por arquivo. O app não executa ordens, não apura impostos e não oferece recomendação individual de investimentos.

Para detalhes, consulte o [guia de importação](docs/importacao-corretoras.md), a [arquitetura de Família](docs/familia-cloudkit.md), a [auditoria de armazenamento e consultas](docs/armazenamento-desempenho.md), o [guia de indicadores](docs/indicadores-e-apis.md), o [suporte](SUPPORT.md) e a [política de privacidade](PRIVACY.md). Para relatar problemas, use o [GitHub Issues](https://github.com/geraldobenedito/iNVEST/issues). Mantenha extratos pessoais, chaves, backups e diagnósticos privados fora das issues.
