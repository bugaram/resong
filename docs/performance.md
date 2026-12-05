# Tamanho e desempenho do resong

## APKs e símbolos

O CI preserva `resong-android.apk` para compatibilidade com os downloads e atualizações existentes. As tags com suporte a APKs divididos também publicam os APKs `arm64-v8a`, `armeabi-v7a` e `x86_64`. O CI compara tamanho, arquitetura, assinatura e versão entre os APKs da mesma execução. Isso não substitui uma chave Android estável para permitir upgrades entre releases diferentes.

O build Android explicita `--tree-shake-icons` (já padrão no release do Flutter) e usa `--split-debug-info`; os símbolos Dart ficam nos artefatos do Actions, não nos arquivos da release. Guarde os símbolos da versão distribuída antes de expirarem. Não ativamos `--obfuscate` por padrão: ele renomeia símbolos, não torna o player mais rápido. Se precisar testar obfuscação, use `--obfuscate` com `--split-debug-info` e preserve o arquivo de símbolos exato desse build.

## Medir

- O APK universal publicado na `v0.2.3` tem **66.680.677 bytes**. No ZIP desse APK, a soma do conteúdo comum comprimido com as bibliotecas de uma única ABI varia de **21,8 a 25,5 MB** (MB decimais). Isso estima a ordem de grandeza, não mede os novos APKs; o tamanho real fica no resumo do CI.
- Para comparar o conteúdo dos binários, use **analyze_android_size** na execução manual de release ou rode `flutter build apk --release --target-platform=android-arm64 --analyze-size` em `app`; abra o JSON gerado em [DevTools → App Size](https://docs.flutter.dev/tools/devtools/app-size).
- Para medir fluidez, execute `flutter run --profile` num dispositivo real e grave a mesma sequência no DevTools: tocar uma faixa, trocar de aba, rolar uma busca longa e voltar ao player. Compare os tempos de frame UI/raster e memória com a versão anterior. O tamanho do APK não mede o desempenho do player.

Referências: [publicação Android](https://docs.flutter.dev/deployment/android), [medição de tamanho](https://docs.flutter.dev/perf/app-size) e [obfuscação](https://docs.flutter.dev/deployment/obfuscate).
