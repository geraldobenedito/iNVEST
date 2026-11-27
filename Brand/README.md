# Identidade iNVEST

A referência escolhida pelo proprietário está em `iNVEST-identidade-aprovada.jpg`. O wordmark preserva a palavra preta com v azul; o ícone usa o símbolo ciano sobre gradiente de azul profundo a azul elétrico.

`iNVEST-icon-master.png` e `iNVEST-wordmark-master.png` foram preparados separadamente com imagegen a partir dessa referência. O wordmark tem fundo transparente. O master do ícone preenche o quadrado inteiro, sem cantos pré-recortados. Os masters não são sobrescritos pelo empacotamento; o ícone anterior está preservado em `iNVEST-wordmark-icon-build-202.png`.

```sh
swift scripts/generate_app_icon.swift
```

O comando gera o ícone e a imagem usada em Ajustes, opacos em 1024 × 1024, e copia o wordmark transparente para seu imageset. O recorte dos cantos do ícone é aplicado pelo iOS. A paleta compartilhada fica em `iNVEST2/Design/Theme.swift`.
