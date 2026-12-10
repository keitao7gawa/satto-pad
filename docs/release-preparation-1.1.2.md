# Satto Pad 1.1.2 リリース準備

2026-12-10｜ローカル準備のみ。公開、タグ作成、GitHub への書き込み、workflow dispatch、push/merge、Homebrew 導入、既存アプリの起動、実メモの変更は行っていません。

## 前提

- 公開済みの最新タグは HTTPS で確認した v1.1.1（`5728930`）。
- GEO01 の受入済み差分（指紋 `431ceeab`）を `a1bf303` に取り込み済み。物理 Escape とクリックアウトは利用者が実機確認済み。この振る舞いと既存の **Floating Note** ブランドは変更しません。
- `1.1.2` は最終の読み取り専用再確認までの暫定版です。
- 既存 tap cask は v1.1.0 を指したままで、この作業では触れていません。

## 変更範囲

- `README.md`：現在のネイティブUI、macOS 15.5以上、GitHub Releases の入手先を反映。既存 Homebrew cask が v1.1.0 の間は Releases の DMG を使う旨も明記。
- `CHANGELOG.md`：v1.1.1（`5728930`）との比較で 1.1.2 の変更点を記載。
- `docs/release-preparation-1.1.2.md`：本書。
- `docs/images/editor.png`、`docs/images/peek.png`：既に用意されていた候補スクリーンショットを参照。新規コピーやバイナリ変更はしていません。
- `SattoPad.xcodeproj/project.pbxproj`：アプリ本体（SattoPad）ターゲットの Debug / Release の `MARKETING_VERSION` のみ `1.1.2` に変更。`CURRENT_PROJECT_VERSION`、Bundle ID、Team、署名方式、ビルドポリシーは変更していません。

## 画面資料

- `docs/images/peek.png`：ショートカット押下中のプレビュー例。
- `docs/images/editor.png`：メニューバーから開く編集画面例。
- どちらも同じ更新系UIの以前の撮影で、内容はダミーメモ「制作メモ」。見た目の参考であり、物理キー、Escape、クリックアウト、ネイティブ操作の検証証拠ではありません。
- 画像はアセットカタログやアプリバンドルには含めず、README から参照するだけです。

## アセットカタログとバンドル所属の確認

- `SattoPad/Assets.xcassets` の AppIcon は 10 個の PNG すべてが `AppIcon.appiconset/Contents.json` に記載されています。
- MenubarIcon は 3 個の PNG すべてが `MenubarIcon.imageset/Contents.json` に記載され、`AppDelegate` の `NSImage(named: "MenubarIcon")` から使用されています。
- AccentColor はファイルを持たない色セットで、`ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor` から参照されています。
- 未参照の画像ファイルや未使用の具象アセットは見つかりませんでした。したがって削除は行っていません。スコープ外の追加調査が必要な項目もありません。
- アプリ本体は `PBXFileSystemSynchronizedRootGroup`（`SattoPad`）に属し、Resources ビルドフェーズは空です。アセットカタログは同期グループから自動的に取り込まれ、AppIcon / AccentColor はビルド設定、MenubarIcon は実行時参照で使われます。
- アセットカタログやバンドル所属の欠落・重複を示す証拠はありません。

## ローカルDMGの確認

OpenCode Go の Task Runner で、既存の回帰38件と macOS 15.5以上向け Universal Release ビルドが通過しました。DMG のチェックサム検証と読み取り専用マウントを行い、ルートの `SattoPad.app`、実行ファイルの両アーキテクチャ、Floating Note のアプリアイコンとメニューバー画像、バンドル内のファイル一覧を確認しました。開発用ファイルの混入は見つかりませんでした。

- 承認用 DMG の SHA-256 は同梱の `SHA256SUMS` に記録しています。公開後の Cask は、CI が実際にアップロードした DMG の SHA-256 を使います。
- Developer ID 署名、公証、別の Mac での Gatekeeper 動作は未確認です。

## 提案する GitHub Release（ローカルのみ）

タイトル：

```text
SattoPad 1.1.2
```

本文：

```markdown
Satto Pad 1.1.2 は、メニューバーからすぐ呼び出せる Floating Note メモの更新です。

- 既存メモの追加・新規作成・切替を整理し、最後に選んだメモを次回も表示
- ショートカット、背景の不透明度、文字サイズを設定ウィンドウで調整
- プレビューの移動・サイズ変更と、位置・サイズの保持
- 外部変更や読み込み競合時に下書きを守る保存処理
- 旧版のメモ設定を引き継ぎ、Escape とクリックアウトでの終了を安定化

**ダウンロード：** `SattoPad.dmg`（Universal、macOS 15.5以上）

**注意：** このDMGは未署名・未公証です。Gatekeeper の確認は別途必要です。
```

`Release DMG` workflow は現在 `generate_release_notes: true` で本文を自動生成するため、上記はローカル承認用の提案です。workflow の変更はこの作業のスコープ外です。

## 既存 tap cask の更新計画（未実施）

対象は既存 tap の `satto-pad` cask。現在の v1.1.0 のまま触れていません。公開承認後、別スコープで次を行います。

1. GitHub Release にアップロードされた `SattoPad.dmg` を取得する。
2. URL を `https://github.com/keitao7gawa/satto-pad/releases/download/v1.1.2/SattoPad.dmg`、version を `1.1.2` にする。
3. SHA-256 は**アップロード済み成果物から算出した最終値**を記録する。ローカルDMGの値は使わず、再ビルドのため同一ともみなしません。
4. 再ダウンロードした成果物の SHA-256 がリリース記録と一致することを確認し、cask の URL・version・sha256 を照合する。
5. `name`、`desc`、homepage、app 名は維持し、version と sha256 を更新する。既存の URL テンプレートには version が反映される。
6. tap へのコミット・push・PR は公開承認後の別作業とする。

記録欄：

- cask URL：`https://github.com/keitao7gawa/satto-pad/releases/download/v1.1.2/SattoPad.dmg`
- version：`1.1.2`
- 最終 SHA-256：`（CI アップロード済み SattoPad.dmg から記入）`

## 公開前の再確認

1. HTTPS で最新公開タグが v1.1.1（`5728930`）のままか、`v1.1.2` が未作成かを読み取り専用で再確認する。
2. Runner のチェック（WorkflowSafety、storage / catalog / overlay / shortcut、Universal Release ビルド）を通す。
3. ローカルDMGは承認判断用とし、公開は明示承認後に `main` で `Release DMG` を `PUBLISH` で実行する。CI はタグ v1.1.2 と成果物を再生成する。
4. Homebrew 更新も承認された場合のみ、公開時に `sync_homebrew` を有効にする。既定は無効。公開後はアップロード成果物の SHA-256 と Cask の値を照合する。詳細は [Homebrew 同期手順](homebrew-auto-sync.md) を参照。
