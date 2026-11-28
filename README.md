<h1 align="center">resong <sub>v0.2.2+4</sub></h1>

<p align="center">Player de música multiplataforma, leve e standalone</p>

<p align="center">
  <img alt="license" src="https://img.shields.io/badge/license-MIT-FFFFFF?style=flat-square&labelColor=0A0A0A" />
  <img alt="version" src="https://img.shields.io/badge/version-v0.2.2%2B4-F5F5F5?style=flat-square&labelColor=0A0A0A" />
  <img alt="status" src="https://img.shields.io/badge/status-stable-F5F5F5?style=flat-square&labelColor=0A0A0A" />
  <img alt="stars" src="https://img.shields.io/badge/stars-0-F5F5F5?style=flat-square&labelColor=0A0A0A" />
  <img alt="platforms" src="https://img.shields.io/badge/platforms-Windows%20%7C%20Linux%20%7C%20Android%20%7C%20iOS-F5F5F5?style=flat-square&labelColor=0A0A0A" />
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-3.47%2B-F5F5F5?style=flat-square&labelColor=0A0A0A" />
  <img alt="Dart" src="https://img.shields.io/badge/Dart-3.13%2B-F5F5F5?style=flat-square&labelColor=0A0A0A" />
</p>

<p align="center"><img src="assets/hero.svg" alt="resong" width="100%" /></p>

[Downloads](#downloads) | [Recursos](#recursos) | [Quick start](#quick-start) | [Arquitetura](#arquitetura) | [Estrutura](#estrutura) | [Builds](#builds-de-release) | [Licença](#licença)

## Sobre

**resong** é um player de música open-source em Flutter com motor local embutido em Dart. Um único código atende Windows, Linux, Android e iOS, com reprodução, busca, letras, downloads e efeitos sem depender de servidor remoto, banco externo ou configuração pesada.

O serviço interno roda em loopback (`127.0.0.1`) dentro do próprio aplicativo. Ele cuida de catálogo, resolução de stream, proxy com suporte a `Range` e HLS, letras, addons e do arquivo local `resong_store.json`.

## Recursos

### Motor e fontes

- **Motor local em Dart:** busca, resolução de áudio, letras e proxy HTTP rodam no mesmo processo do app.
- **Fontes nativas:** YouTube Music, SoundCloud, Audius e Apple Music via iTunes.
- **Spotify opcional:** busca por link público, ISRC e catálogo após configurar credenciais em **Configurações → Fontes → Spotify**.
- **Addons BitChord:** adicione, reordene e verifique a saúde de fontes externas compatíveis direto pelo app.
- **Conjunto atual:** Deezer e Internet Archive não fazem parte deste build. Fontes com preview curto ou catálogo instável não entram na fila de reprodução.

### Interface

- **Desktop (`>= 860px`):** sidebar fixa com biblioteca expansível, linha superior de utilitários, menu de conta no avatar, player expandido com painéis de Letras, Fila e Equalizador, e controle de volume por hover na barra inferior.
- **Paleta viva:** a cor da capa atual percorre toda a casca desktop, incluindo topo, sidebar, fundo e transições. Não fica uma faixa preta desconectada do restante da interface.
- **Mobile (`< 860px`):** mini-player flutuante, navegação em vidro fosco, gestos e transições com física spring via Flight.
- **Perfis de artista:** clique no nome do artista na faixa atual, em listas ou no player para ver populares, discografia e catálogo completo.

### Áudio e letras

- **Playback:** `just_audio` com `media_kit` no Windows e Linux; `audio_service` no Android e iOS.
- **Notificação e tela de bloqueio:** faixa atual, capa e controles no Android e iOS. No Android, `POST_NOTIFICATIONS` é solicitado em runtime, o ícone é `drawable/ic_stat_music` e o serviço em primeiro plano não é derrubado ao pausar.
- **Efeitos:** equalizador de 5 bandas, 8D, Bass Boost, Gapless, crossfade e normalização de volume.
- **Letras sincronizadas:** ranking entre LyricsPlus, NetEase (YRC/LRC), LRCLIB, YouTube Music e addons, com Karaoke palavra por palavra, vocal de fundo, romanização e tradução.

### Offline e privacidade

- **Downloads com tags:** faixas salvas localmente com metadados e capa gravados no próprio MP3/MP4.
- **Início resiliente:** sem rede, a home mostra aviso de modo offline junto com downloads, recentes, curtidas e playlists locais.
- **Perfil simples:** nome de exibição, bio e foto local. Sem login, sem `@usuário` e sem rastro externo. O histórico pode ser limpo em **Configurações → Privacidade → Limpar histórico de escutas**.

### Atualização automática

- Ao abrir, o app consulta o último GitHub Release de `fraudar/resong`.
- Se houver tag mais nova, baixa `.apk`, `.exe` ou `.deb` conforme a plataforma, mostra progresso e abre o instalador.
- No iOS, macOS e Web, abre a página do release.
- Também há **Configurações → Atualizações → Verificar atualizações**.

## Downloads

| Plataforma | Artefato | Origem | Observação |
| :--- | :--- | :--- | :--- |
| Windows x64 | `resong-windows-x64.exe` | [build-windows.yml](.github/workflows/build-windows.yml) | Instalador Inno Setup anexado à release ao enviar tag `v*` |
| Linux x64 | `resong-linux-x64.deb` e `.tar.gz` | [build-linux.yml](.github/workflows/build-linux.yml) | Gerados em `ubuntu-latest` com GTK3 e libmpv |
| Android | `resong-android.apk` | [build-android.yml](.github/workflows/build-android.yml) | Build e release automáticos ao enviar tag `v*` |
| iOS | `resong-ios-unsigned.ipa` | [build-ios.yml](.github/workflows/build-ios.yml) | IPA sem assinatura para AltStore, SideStore ou Sideloadly |

Builds nativos de Linux exigem GTK3/libmpv; iOS exige macOS e Xcode. Os workflows em `.github/workflows/` produzem os pacotes na nuvem.

## Quick start

Requisitos:

- Flutter **3.47+** e Dart **3.13+**
- Windows: Visual Studio Build Tools 2022 com Desktop development with C++, Windows 10/11 SDK e Inno Setup 6 para o instalador
- Linux: Clang, CMake, Ninja, `pkg-config`, `libgtk-3-dev`, `liblzma-dev` e `libmpv-dev`
- Android: Android SDK e Java 17
- iOS: macOS, Xcode e CocoaPods

```bash
cd app
flutter pub get
flutter analyze
flutter test
flutter run -d windows
```

Troque o alvo conforme a máquina:

```bash
flutter run -d linux
flutter run -d android
flutter run -d ios
flutter run -d chrome
```

<p align="center"><img src="assets/terminal.svg" alt="terminal" width="100%" /></p>

## Configuração

| Item | Onde fica | Padrão |
| :--- | :--- | :--- |
| Spotify | Configurações → Fontes → Spotify | Desativado; sem credenciais salvas |
| Audius | Configurações → Fontes | Ativado |
| Apple Music (iTunes) | Configurações → Fontes | Ativado |
| Addons BitChord | Configurações → Fontes → Protocolo BitChord | Lista vazia |
| Tema e paleta | Configurações → Aparência | Segue a capa atual |
| Atualizações | Configurações → Atualizações | GitHub Release de `fraudar/resong` |

Nenhuma chave é necessária para usar as fontes nativas. Credenciais do Spotify ficam no armazenamento local do app e nunca são versionadas.

## Arquitetura

```mermaid
flowchart LR
  ui[Flutter UI]
  state[Riverpod State]
  player[just_audio / media_kit / audio_service]
  engine[LocalEngineServer em Dart]
  store[resong_store.json]
  sources[YT Music / SoundCloud / Audius / iTunes / Spotify]
  addons[Addons BitChord]
  lyrics[Letras: LyricsPlus / NetEase / LRCLIB / YTM]
  proxy[Proxy Range + HLS em 127.0.0.1]
  out[Áudio / Capas / Letras / Downloads]

  ui --> state
  state --> player
  state --> engine
  engine --> sources
  engine --> addons
  engine --> lyrics
  engine --> proxy
  engine --> store
  proxy --> player
  player --> out
```

## Estrutura

```text
resong/
├── .github/
│   └── workflows/
│       ├── build-android.yml
│       ├── build-ios.yml
│       ├── build-linux.yml
│       └── build-windows.yml
├── app/
│   ├── lib/
│   │   ├── core/
│   │   │   ├── api.dart
│   │   │   ├── artwork_url.dart
│   │   │   ├── audio_tags.dart
│   │   │   ├── format.dart
│   │   │   ├── local_image.dart
│   │   │   ├── md5.dart
│   │   │   ├── models.dart
│   │   │   ├── palette.dart
│   │   │   └── theme.dart
│   │   ├── engine/
│   │   │   ├── addon_client.dart
│   │   │   ├── audius_client.dart
│   │   │   ├── engine_utils.dart
│   │   │   ├── itunes_client.dart
│   │   │   ├── local_engine.dart
│   │   │   ├── local_engine_io.dart
│   │   │   ├── local_engine_stub.dart
│   │   │   ├── local_store.dart
│   │   │   ├── lyrics_engine.dart
│   │   │   ├── soundcloud_client.dart
│   │   │   ├── spotify_client.dart
│   │   │   ├── stream_resolver.dart
│   │   │   ├── translate_engine.dart
│   │   │   └── ytmusic_client.dart
│   │   ├── screens/
│   │   │   ├── audio_fx_sheet.dart
│   │   │   ├── desktop_player.dart
│   │   │   ├── detail_screen.dart
│   │   │   ├── home_screen.dart
│   │   │   ├── library_screen.dart
│   │   │   ├── player_screen.dart
│   │   │   ├── profile_screen.dart
│   │   │   ├── queue_screen.dart
│   │   │   ├── search_screen.dart
│   │   │   ├── settings_screen.dart
│   │   │   └── shell.dart
│   │   ├── state/
│   │   │   ├── audio_fx.dart
│   │   │   ├── library.dart
│   │   │   ├── local_downloads_platform.dart
│   │   │   ├── lyrics_cache.dart
│   │   │   ├── player.dart
│   │   │   ├── playlist_cover_store.dart
│   │   │   ├── providers.dart
│   │   │   ├── scrobbles.dart
│   │   │   ├── settings.dart
│   │   │   ├── sources.dart
│   │   │   ├── update_platform.dart
│   │   │   └── updater.dart
│   │   ├── widgets/
│   │   │   ├── artist_link.dart
│   │   │   ├── artwork.dart
│   │   │   ├── collection_hero_layout.dart
│   │   │   ├── flight.dart
│   │   │   ├── glass.dart
│   │   │   ├── liquid_wave_backdrop.dart
│   │   │   ├── lyrics_panel.dart
│   │   │   ├── mini_player.dart
│   │   │   ├── sections.dart
│   │   │   ├── track_tile.dart
│   │   │   ├── update_dialog.dart
│   │   │   ├── volume_control.dart
│   │   │   └── wave_seek_bar.dart
│   │   └── main.dart
│   ├── android/
│   │   └── app/src/main/
│   │       ├── AndroidManifest.xml
│   │       ├── kotlin/dev/resong/resong/MainActivity.kt
│   │       └── res/drawable/ic_stat_music.xml
│   ├── ios/
│   ├── linux/packaging/
│   ├── test/
│   │   └── widget_test.dart
│   ├── web/
│   ├── windows/installer/
│   │   └── resong.iss
│   ├── analysis_options.yaml
│   └── pubspec.yaml
├── assets/
│   ├── hero.svg
│   └── terminal.svg
├── .gitignore
├── LICENSE
└── README.md
```

## Builds de release

### Windows

```bash
cd app
flutter build windows --release
iscc windows/installer/resong.iss
```

O instalador sai em `releases/resong-windows-x64.exe`. O workflow Windows já ajusta a versão do `.iss` a partir da tag.

### Linux

```bash
cd app
flutter build linux --release
```

O bundle fica em `app/build/linux/x64/release/bundle`. O workflow gera também `.deb` e `.tar.gz`.

### Android

```bash
cd app
flutter build apk --release
```

O APK sai em `app/build/app/outputs/flutter-apk/app-release.apk`.

### iOS

```bash
cd app
flutter build ios --release --no-codesign
# ou, com assinatura:
flutter build ipa --release
```

O workflow iOS empacota o `Runner.app` em `resong-ios-unsigned.ipa`.

## Publicar atualização

1. Incremente a versão em `app/pubspec.yaml`.
2. Confirme que os testes e a análise passaram.
3. Envie a tag:

```bash
git tag vX.Y.Z
git push origin vX.Y.Z
```

4. O workflow da plataforma anexa o artefato à release com o mesmo nome da tag.
5. O app detecta a nova tag no próximo startup.

## CI

| Workflow | Gatilho | Saída |
| :--- | :--- | :--- |
| `build-windows.yml` | tag `v*` ou `workflow_dispatch` | Instalador `.exe` na release |
| `build-android.yml` | tag `v*` ou `workflow_dispatch` | APK na release |
| `build-linux.yml` | push em `main`/`master` tocando `app/**` | Artefatos `.deb` e `.tar.gz` |
| `build-ios.yml` | push em `main`/`master` tocando `app/**` | IPA sem assinatura como artefato |

## Verificação

```bash
cd app
flutter pub get
flutter analyze
flutter test
```

O teste de widget cobre fontes nativas, addons BitChord, parsing de `SourcesSnapshot`, resolvedores e telas de detalhe.

## Licença

Distribuído sob a licença [MIT](LICENSE).

resong é independente e não possui afiliação com YouTube, SoundCloud, Spotify, Audius ou Apple Music.

---
<sub>readkit.project/v1 · MIT · fraudar · <a href="https://github.com/fraudar/resong">repo</a></sub>
