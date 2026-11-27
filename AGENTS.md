# iNVEST

## Versão e build

- Por orientação do proprietário, mantenha a versão pública em **2.0** (`MARKETING_VERSION`). Não crie versões 2.0.1, 2.1 ou semelhantes sem uma nova instrução explícita.
- Incremente somente o build (`CURRENT_PROJECT_VERSION`) a cada conjunto de ajustes concluído. Não incremente a cada compilação ou teste.
- A fonte dos números é `config/version.json`. Use `python3 scripts/generate_xcode_project.py --increment-build` para incrementar o build e regenerar o projeto; sem a opção, a regeneração preserva o número atual.
- A versão exibida no aplicativo deve vir dos metadados do bundle.

## Identidade

- A identidade aprovada está em `Brand/iNVEST-identidade-aprovada.jpg`: wordmark preto com v azul e ícone com símbolo ciano sobre gradiente azul profundo. Preserve as formas e use os masters separados em `Brand`.
- A experiência inteira usa a paleta central de `Theme.swift`: azul para ações, ciano nos destaques sobre fundos escuros, superfícies claras e texto de alto contraste. Cor nunca deve ser a única identificação de estado ou classe.
- Priorize ações com texto, importação guiada, controles nativos, áreas de toque de pelo menos 44 pontos e layouts que acomodem texto ampliado. Os números financeiros precisam conservar fonte, data e significado.
- Preserve os arquivos originais do projeto Xamarin como referência.
