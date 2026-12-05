# Discord Rich Presence no resong

## Windows e Linux

Em **Configurações → Discord Rich Presence**, ative a integração e mantenha o Discord Desktop aberto no mesmo computador. A opção fica desligada por padrão. O resong usa o Application ID público em uma conexão local (named pipe no Windows, socket Unix no Linux), sem OAuth, Social SDK ou token de bot. No Discord, o compartilhamento de atividade também precisa estar permitido.

O resong envia título, artista e um botão “Baixar resong” enquanto uma faixa toca. Quando a faixa tem uma capa pública de um CDN conhecido, ela é a imagem grande e a logo do resong fica no ícone pequeno. Se a capa não puder ser compartilhada, a logo vira a imagem principal. Arquivos locais, endereços privados e parâmetros da URL não são compartilhados. Ao pausar, terminar ou desativar, a atividade é limpa. Se o cliente fechar ou não estiver aberto, a reprodução segue normalmente e o resong tenta se reconectar enquanto há uma faixa tocando. A versão web do Discord não oferece este IPC.

## Android e iOS: vinculação opcional

O resong tem um conector Dart entre o player e os runners nativos. Builds móveis sem o Social SDK exibem a integração como indisponível e não compartilham a atividade.

## Pré-requisitos para a integração nativa

- Abrir o app do resong no [Discord Developer Portal](https://discord.com/developers/applications/1578747038160519200/information). Descrever o resong como player de música e habilitar o **Discord Social SDK** em **Getting Started**. Os arquivos oficiais ficam em **Downloads**.
- Baixar o C++ Social SDK oficial na página do próprio app. Provisionar os arquivos para os builders autorizados; não adicionar a distribuição avulsa do SDK ao repositório.
- Em **OAuth2**, habilitar **Public Client** para o fluxo nativo sem backend e cadastrar `discord-1578747038160519200:/authorize/callback`. O redirecionamento mobile tem só uma barra depois de `:`. Não embutir Client Secret nem usar bot token para publicar atividade de um usuário.

## Contrato nativo

Canal Flutter `resong/discord_presence`:

- `getStatus` retorna `unavailable`, `disconnected` ou `linked` (somente após o SDK estar pronto).
- `authorize` abre o fluxo nativo com os escopos de presença `openid sdk.social_layer_presence`. Usar o verifier criado pelo SDK, o código retornado e o redirect devolvido pelo callback na troca de tokens. Usar armazenamento seguro do sistema se a sessão persistir após reiniciar.
- `setActivity` recebe somente `{type: "listening", title, artist}`. Não envia arquivos, histórico, token ou caminho local ao Dart. O nativo traduz para `Listening` e aplica os limites do SDK.
- `clearActivity` limpa a atividade quando a faixa para, pausa ou deixa de estar disponível. Limpar também no encerramento do app.
- `disconnect` limpa a atividade, desconecta a sessão e revoga/descarta credenciais da integração.

Só o título e o artista da faixa em reprodução são encaminhados pelo Dart, e somente quando `getStatus` confirma uma conta vinculada.

## Leads por plataforma

- **Android:** o bridge Kotlin/JNI já está na atividade existente. Definir `RESONG_DISCORD_ANDROID_AAR` com o caminho do `discord_partner_sdk.aar` oficial. Se os headers correspondentes não vierem no AAR, definir também `RESONG_DISCORD_ANDROID_INCLUDE_DIR`. Sem o AAR, o build não registra o esquema OAuth e a integração fica indisponível.
- **iOS:** o bridge Objective-C++ já está no Runner. No Mac, seguir [a configuração opt-in do Xcode](../app/ios/DISCORD_SOCIAL_SDK.md) para adicionar o XCFramework oficial com Embed & Sign, registrar o esquema OAuth e testar em um iPhone com build assinada.

Referências: [autorização em C++](https://docs.discord.com/developers/discord-social-sdk/getting-started/using-c%2B%2B), [vínculo no mobile](https://docs.discord.com/developers/discord-social-sdk/development-guides/account-linking-on-mobile), [matriz de plataformas](https://docs.discord.com/developers/discord-social-sdk/core-concepts/platform-compatibility).

Para testar, no desktop confira conexão, troca de faixa, pausa, desligamento e reconexão. No mobile, confira também autorizar/cancelar e falhas de login. Não registre tokens nos logs dos testes.
