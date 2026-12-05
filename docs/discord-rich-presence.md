# Discord Rich Presence no resong

O resong tem um conector Dart entre o player e os runners nativos. Builds sem o Social SDK exibem a integração como indisponível e não compartilham a atividade. Não há OAuth funcional nesses builds.

## Pré-requisitos para a integração nativa

- Abrir o app do resong no [Discord Developer Portal](https://discord.com/developers/applications/1578747038160519200/information). Descrever o resong como player de música e habilitar o **Discord Social SDK** em **Getting Started**. Os arquivos oficiais ficam em **Downloads**.
- Baixar o C++ Social SDK oficial na página do próprio app. Provisionar os arquivos para os builders autorizados; não adicionar a distribuição avulsa do SDK ao repositório.
- Em **OAuth2**, habilitar **Public Client** para o fluxo nativo sem backend e cadastrar `http://127.0.0.1/callback` (desktop) e `discord-1578747038160519200:/authorize/callback` (mobile). O redirecionamento mobile tem só uma barra depois de `:`. Não embutir Client Secret nem usar bot token para publicar atividade de um usuário.

## Contrato nativo

Canal Flutter `resong/discord_presence`:

- `getStatus` retorna `unavailable`, `disconnected` ou `linked` (somente após o SDK estar pronto).
- `authorize` abre o fluxo nativo com os escopos de presença `openid sdk.social_layer_presence`. Usar o verifier criado pelo SDK, o código retornado e o redirect devolvido pelo callback na troca de tokens. Usar armazenamento seguro do sistema se a sessão persistir após reiniciar.
- `setActivity` recebe somente `{type: "listening", title, artist}`. Não envia arquivos, histórico, token ou caminho local ao Dart. O nativo traduz para `Listening` e aplica os limites do SDK.
- `clearActivity` limpa a atividade quando a faixa para, pausa ou deixa de estar disponível. Limpar também no encerramento do app.
- `disconnect` limpa a atividade, desconecta a sessão e revoga/descarta credenciais da integração.

Só o título e o artista da faixa em reprodução são encaminhados pelo Dart, e somente quando `getStatus` confirma uma conta vinculada.

## Leads por plataforma

- **Windows:** definir `$env:RESONG_DISCORD_SDK_ROOT` com a pasta da distribuição C++ para a arquitetura do build. Ela precisa conter `include/discordpp.h`, `lib/release/discord_partner_sdk.lib` e `bin/release/discord_partner_sdk.dll`. O CMake inclui a DLL ao lado do executável. O bridge C++20 é opcional; sem esses arquivos o OAuth não está habilitado. O Flutter no Windows também precisa de suporte a links simbólicos para compilar os plugins.
- **Android:** o bridge Kotlin/JNI já está na atividade existente. Definir `RESONG_DISCORD_ANDROID_AAR` com o caminho do `discord_partner_sdk.aar` oficial. Se os headers correspondentes não vierem no AAR, definir também `RESONG_DISCORD_ANDROID_INCLUDE_DIR`. Sem o AAR, o build não registra o esquema OAuth e a integração fica indisponível.
- **iOS:** o bridge Objective-C++ já está no Runner. No Mac, seguir [a configuração opt-in do Xcode](../app/ios/DISCORD_SOCIAL_SDK.md) para adicionar o XCFramework oficial com Embed & Sign, registrar o esquema OAuth e testar em um iPhone com build assinada.

Referências: [autorização em C++](https://docs.discord.com/developers/discord-social-sdk/getting-started/using-c%2B%2B), [vínculo no mobile](https://docs.discord.com/developers/discord-social-sdk/development-guides/account-linking-on-mobile), [matriz de plataformas](https://docs.discord.com/developers/discord-social-sdk/core-concepts/platform-compatibility).

Para fechar a integração, testar autorizar/cancelar, troca de faixa, pausa e retomada, desconexão, reinício do app e falhas de login em Windows, Android e iOS. Não registrar tokens nos logs dos testes.
