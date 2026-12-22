# Mac でのビルドと実機へのインストール

`.github/workflows/build-ipa.yml` の手順を Mac 上で順に実行し、自分の Apple Developer Team で署名して iPhone に入れる。

- `run-workflow.py`: workflow の `run:` の手順を、GitHub の runner と同じ順に実行する。"Archive (unsigned)" の手前で止まる
  - 飛ばすもの: `uses:` の手順 (checkout / cache / artifact)、"Select newest Xcode" (sudo で xcode-select するため。今の Xcode を使う)、"Check ..." の手順 (`--checks` を付けると実行する)
  - `GITHUB_ENV` / `GITHUB_PATH` / `GITHUB_OUTPUT`、`if:`、`continue-on-error`、`${{ ... }}` を再現する。cache は常にヒットしない扱い
  - 状態は `tools/local-build/state.json`、手順ごとのログは `tools/local-build/logs/NNN-<手順名>.log`。状態は手順の番号で持つので、workflow の手順が増減したら `state.json` を消して最初から実行する
- `sign-install.sh`: Team `QXF7ZWFA28`、Bundle ID `com.thebcd69.bcd.QXF7ZWFA28` で署名付きの `archive` (Debug) を作り、`devicectl` で iPhone に入れる。`TEAM` / `BUNDLE_ID` / `DEVICE` は環境変数で変えられる

## 取得

```sh
git clone --recursive https://github.com/ssig33/bcd-games.git
```

サブモジュールは `ssig33/bcd-wine`、`ssig33/bcd-fex`、`ssig33/bcd-dxmt`、`ssig33/bcd-dock` から取る。

## 前提 (一度だけ)

- Xcode (27.3 で確認)、Apple Development 証明書、iPhone が Team に登録済み
- Metal Toolchain: `xcodebuild -downloadComponent MetalToolchain`
- `brew install llvm@22` (KosmicKrisp と DXC 用。bison / llvm / lld / ninja / meson などは workflow の手順が brew で入れる)
- pip 版 cmake (FEX の mingw ビルド用):

```sh
uv venv tools/local-build/cmake-venv
uv pip install --python tools/local-build/cmake-venv/bin/python cmake
```

- Metal Shader Converter の iOS 用 dylib (4.0 beta 4) を置く。Apple の契約で配布されるもので、この版はリポジトリに入れていない。pkg は非公開リポジトリ `ssig33/bcd-build-deps` にある。`build/madeira-d3d12/deps.sh` がハッシュを照合する:

```sh
gh repo clone ssig33/bcd-build-deps /tmp/bcd-build-deps
(cd /tmp/bcd-build-deps && shasum -a 256 -c SHA256SUMS)
pkgutil --expand-full "/tmp/bcd-build-deps/Metal Shader Converter 4.0 beta 4.pkg" /tmp/msc
cp /tmp/msc/MetalShaderConverter.pkg/Payload/usr/local/lib_iOS/libmetalirconverter.dylib app/Madeira/d3d12/libmetalirconverter.dylib
```

## 実行

```sh
uv run --script tools/local-build/run-workflow.py   # 続きから実行
tools/local-build/sign-install.sh                   # 署名付き archive とインストール (--no-install でビルドだけ)
```

- `--list`: 手順の番号と状態を表示
- `--redo 280-283,455`: 指定した手順を未実行に戻して、続きから実行
- `--from N`: N 以降をすべて未実行に戻す
- ソースを変えたあと: 変更した部品を作る手順を `--redo` してから `sign-install.sh`。Swift / Objective-C だけの変更なら `sign-install.sh` だけでよい

## この Mac 用の上書き (`LOCAL_OVERRIDES`)

GitHub の runner との環境の違いを、`run-workflow.py` の `LOCAL_OVERRIDES` で手順ごとに吸収している。キーは手順名なので、workflow で手順名が変わったら合わせる。

- Build KosmicKrisp for iOS: `KK_LLVM_CONFIG=/opt/homebrew/opt/llvm@22/bin/llvm-config`。Homebrew の llvm が 23 で、スクリプトは 21 と 22 にしか対応していない
- Build xtajit64.dll / Build xtajit.dll: pip 版 cmake を PATH の先頭に置き、`/opt/homebrew/bin` をシンボリックリンクの集まり (`tools/local-build/shim/bin`) に差し替え、`/opt/homebrew/sbin` を外す。Homebrew の cmake と PATH の両方から `/opt/homebrew` が検索先になり、Homebrew の `fmt` を拾って configure が失敗するため
- Build dxcompiler.dll: `/opt/homebrew/opt/llvm@22/bin` を PATH の先頭に置く。DXC は生成したヘッダーを clang-format の出力と突き合わせて検証し、llvm 23 の clang-format では整形が合わない

## 既知の差

- 手順 418 (LLVM 15.0.7 for iOS)、567 (d3d8to9.dll)、568 (cnc-ddraw.dll) は continue-on-error で失敗する。d3d8to9 と cnc-ddraw は `third-party/d3d8to9` と `third-party/cnc-ddraw` の `SHA256SUMS` の照合に失敗するためで、`env.MADEIRA_D3D8 = d3d9` と `env.MADEIRA_DDRAW = cnc` が効かないだけ
- workflow の手順は追跡中のファイル (`app/Madeira/Info.plist`、`app/Madeira/*-windows/*.dll` など) とサブモジュールを書き換え、ビルドログの一部をリポジトリの直下に作る。CI と同じ動きなので、手元では元に戻さずに使う

## 二度目以降のビルドでつまずく点

workflow は未加工の clone から 1 回通す前提で書かれている。同じ作業ツリーでやり直すときは、次の点で失敗する。

- サブモジュールにはビルドの手順でパッチが当たる。途中からやり直すと二重に当たり、`d3d11-src.dll` などが「サブモジュールが未加工でない」としてビルドされない。やり直すときは各サブモジュールで `git reset --hard && git clean -fd` をして `git submodule update --init --recursive` し、`state.json` を消して最初から実行する
- `research/freetype` が残っていると、clone の手順が失敗する。消してから続ける
- Xcode や Homebrew の meson を更新すると、古い SDK や meson で作ったビルドディレクトリで失敗する。該当するものを消して作り直させる: `build/mesa-ios/obj`、`toolchains/kosmickrisp/playport/build-ios`、`toolchains/kosmickrisp/playport/build-native`、`wine/build-arm64ec`、`wine/build-i386`、`FEX/build-arm64ec`、`FEX/build-wow64`、`dxmt/build-pe-i386`

## 署名・インストールでつまずく点

- `sign-install.sh` はビルドの間だけ `project.pbxproj` の MemoryHost の Bundle ID を `$(MADEIRA_BUNDLE_IDENTIFIER).MemoryHost` に書き換え、終わると元に戻す (埋め込む拡張の ID はアプリの ID で始まる必要があるため)
- `build` ではなく `archive` を使う。`build` だと `Madeira.debug.dylib` が入り、起動直後に `abort_could_not_find_entry_point___debug_dylib` で落ちる
- 拡張 (JITHelper / MemoryHost) はワイルドカードの Team Provisioning Profile で署名される。手元に古いワイルドカードのプロファイル (その iPhone を含まない) が残っていると、インストールが `0xe8008012 (This provisioning profile cannot be installed on this device.)` で失敗する。`~/Library/Developer/Xcode/UserData/Provisioning Profiles/` から該当ファイルを退避してビルドし直すと、Xcode が新しいものを取り直す
- `devicectl device process launch` は iPhone のロックが解除されていないと失敗する
