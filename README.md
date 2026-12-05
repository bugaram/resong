<p align="center">
  <img src="assets/hero.svg" alt="resong — Player de música local-first" width="100%" />
</p>

<p align="center">
  <a href="LICENSE"><img src="assets/readme/license-badge.svg" alt="Licença MIT" /></a>
  <a href="https://github.com/bugaram/resong/releases/tag/v0.2.2"><img src="assets/readme/version-badge.svg" alt="Versão v0.2.2" /></a>
  <a href="#downloads"><img src="assets/readme/platforms-badge.svg" alt="4 plataformas" /></a>
</p>

# resong

**Um player open-source para ouvir, organizar e baixar músicas.** O resong reúne YouTube Music, SoundCloud e Audius numa biblioteca local. O motor roda dentro do app, sem servidor próprio ou conta do resong. Busca e streaming precisam de internet; faixas baixadas e playlists locais ficam disponíveis offline.

**[Baixar o resong](https://github.com/bugaram/resong/releases/latest)** · [Recursos](#recursos) · [Compilar](#compilar) · [Arquitetura](#arquitetura)

## Downloads

Abra **Assets** na [release mais recente](https://github.com/bugaram/resong/releases/latest). Os links diretos abaixo são da `v0.2.2`; Linux e iOS estão listados como formatos gerados pelo pipeline, mas não foram anexados a essa release.

| Plataforma | Arquivo | Como instalar |
| --- | --- | --- |
| Windows x64 | [`resong-windows-x64.exe`](https://github.com/bugaram/resong/releases/download/v0.2.2/resong-windows-x64.exe) | Abra o instalador. |
| Android | [`resong-android.apk`](https://github.com/bugaram/resong/releases/download/v0.2.2/resong-android.apk) | Abra o APK no dispositivo. O Android pode pedir permissão para instalar apps dessa fonte. |
| Linux x64 | `resong-linux-x64.deb` ou `resong-linux-x64.tar.gz` | Use o `.deb` em Debian/Ubuntu ou extraia o `.tar.gz` e siga as instruções do pacote. |
| iOS | `resong-ios-unsigned.ipa` | IPA sem assinatura; precisa ser assinado para sideload. Não é um download da App Store. |

## Recursos

- **Busca e reprodução:** YouTube Music, SoundCloud e Audius. Addons compatíveis com BitChord podem ser gerenciados em **Configurações → Fontes**.
- **Biblioteca offline:** favoritos, histórico, playlists e downloads. Quando disponíveis, metadados e capa são gravados nos arquivos baixados.
- **Letras e áudio:** letras sincronizadas, karaokê palavra por palavra quando a fonte oferece esse formato, equalizador de cinco bandas, Bass Boost, áudio 8D e crossfade.
- **Interface adaptável:** sidebar e painéis no desktop, mini-player e gestos no celular. A paleta pode acompanhar a capa da faixa atual.
- **Privacidade:** perfil e histórico ficam no dispositivo. O histórico de escutas pode ser apagado em **Configurações → Privacidade**.

<details>
<summary><strong>Playlists e integrações na versão em desenvolvimento</strong></summary>

- **Importação:** links públicos de playlists do YouTube, YouTube Music e SoundCloud; também aceita M3U/JSPF. No Spotify, a prévia pública pode ser parcial: para importar as faixas registradas no [export da conta](https://support.spotify.com/article/understanding-my-data/), use **Escolher JSON** e selecione `Playlist1.json` ou outra parte do export. O Spotify fornece metadados, não áudio.
- **Bandcamp, Genius e MusicBrainz:** Bandcamp reproduz o áudio exposto no player público; Genius pode fornecer letras sem sincronização; MusicBrainz complementa a discografia dos artistas.
- **Discord Rich Presence:** a integração de conta exige um build provisionado com o Social SDK oficial. O SDK não é necessário para compilar o app padrão.

</details>

## Compilar

<p align="center">
  <img src="assets/terminal.svg" alt="Terminal animado com comandos de desenvolvimento do resong" width="100%" />
</p>

Use Flutter **3.47+** e Dart **3.13+**. O pipeline usa Flutter **3.47.9**.

| Plataforma | Requisitos adicionais |
| --- | --- |
| Windows | Visual Studio 2022 com desenvolvimento para desktop com C++, Windows SDK e Inno Setup 6 para gerar o instalador. |
| Linux | Clang, CMake, Ninja, `pkg-config`, `libgtk-3-dev`, `liblzma-dev` e `libmpv-dev`. |
| Android | Android SDK e Java 17. |
| iOS | macOS, Xcode e CocoaPods. |

```bash
git clone https://github.com/bugaram/resong.git
cd resong/app
flutter pub get
flutter analyze
flutter test --exclude-tags=live
flutter devices
flutter run -d <id-do-dispositivo>
```

O teste de streaming que consulta o YouTube é separado da suíte padrão acima. Para executá-lo com rede, rode `flutter test test/stream_probe_test.dart` no diretório `app`.

<details>
<summary><strong>Builds de release e CI</strong></summary>

Execute no diretório `app`:

- **Windows:** `flutter build windows --release`, depois `iscc windows/installer/resong.iss`.
- **Linux:** `flutter build linux --release` gera o bundle. O workflow empacota `.deb` e `.tar.gz`.
- **Android:** `flutter build apk --release` gera `build/app/outputs/flutter-apk/app-release.apk`.
- **iOS:** `flutter build ios --release --no-codesign` gera o `Runner.app`. O workflow monta o IPA sem assinatura; para um IPA assinado, configure o Xcode e use `flutter build ipa --release`.

O [workflow de release](.github/workflows/release.yml) valida se a versão em [`app/pubspec.yaml`](app/pubspec.yaml) corresponde à tag `vX.Y.Z`, roda os testes e aguarda os quatro builds antes de publicar os cinco pacotes. Também pode ser executado manualmente com uma tag existente; por padrão, a execução manual só valida e gera artefatos.

</details>

## Arquitetura

<p align="center">
  <img src="assets/readme/architecture.svg" alt="Arquitetura: Flutter → Riverpod → motor Dart com proxy local → serviços de música" width="100%" />
</p>

O estado da interface é gerenciado pelo Riverpod. O motor em Dart roda no próprio processo e expõe um proxy HTTP em `127.0.0.1` com suporte a requisições `Range` e HLS. Faixas, playlists e preferências são gerenciadas localmente; o motor consulta as fontes externas quando necessário.

- [`app/lib/engine/`](app/lib/engine/) — fontes, resolução de áudio, proxy e persistência local.
- [`app/lib/state/`](app/lib/state/) — player, biblioteca, preferências e atualizações.
- [`app/lib/screens/`](app/lib/screens/) e [`app/lib/widgets/`](app/lib/widgets/) — interface e componentes.

<details>
<summary><strong>Identidade visual do README</strong></summary>

Os cards e o terminal vêm do [Readkit](https://github.com/bugaram/readkit), com uma paleta roxa definida em [`assets/readkit.project.json`](assets/readkit.project.json). Para regenerar os SVGs, execute `python tools/generate-readme-art.py` com o Readkit rodando localmente.

</details>

## Licença

[MIT](LICENSE). O resong é independente e não tem afiliação com as plataformas de música que integra.
