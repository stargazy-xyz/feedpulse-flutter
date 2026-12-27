# FeedPulse Flutter — エージェント向けガイド

FeedPulse（Cloudflare Workers 上のフィードバック収集・配信 SaaS）の Flutter 向けクライアント。Flutter / Dart ベースのクロスプラットフォームアプリ。
バックエンド API は `stargazy-xyz/feedpulse-web` の `apps/ingest`（公開 API）。API の仕様変更はそちらを正とする。

定義されていないコマンドを推測で書かない。

## 構成

- `lib/`: Dart の SDK 本体（公開 API は `lib/feedpulse.dart`、実装は `lib/src/`）
- `test/`: `flutter_test` のテスト。`test/fixtures/contract.json` が API 契約 fixture（`client_test.dart` が読む）
- `ios/`・`android/`: ネイティブ側のプラグイン（App Attest / Play Integrity、設定の保存。`pubspec.yaml` の `flutter.plugin` で宣言）。`analysis_options.yaml` は `ios/`・`android/` を解析対象から外している
- `example/`: サンプルアプリ（`flutter pub get` は `example/` にも実行される。iOS の Runner を含む）
- `e2e/`: `@e2e-dev/mobile` による example アプリの E2E（iOS シミュレーター）。手順は README の「E2E」。公開パッケージには含めない（`.pubignore`）

## 検証

次のコマンドをローカルで実行する。デプロイ作業以外の検証用CI（GitHub Actions 等）は作らない。PR 作成前に `flutter analyze`、`flutter test`、`dart pub publish --dry-run` をローカルで実行し、すべて成功させる。実行できない場合や失敗した場合は PR を作成しない。CI を追加してよいのはデプロイ作業だけ。Branch protection に必須の `CI` ステータスチェックが設定されている場合は外す。

```sh
flutter pub get
flutter analyze
flutter test
dart pub publish --dry-run
```

`pubspec.yaml` の `environment.flutter` を満たす Flutter で実行する。`flutter`・`dart` が asdf の shim で、既定のバージョンが制約より古いときは、コマンドの前に `ASDF_FLUTTER_VERSION=<制約を満たす版>`（`asdf list flutter` で確認）を付ける。

`--dry-run` は警告 0 が条件。`dart format` は変更したファイルだけに実行する（`lib`・`test` 全体に掛けると無関係なファイルまで整形される）。変更前の内容が未整形のファイルは、変更ファイルに限っても全体が整形されるため適用しない（`git show origin/main:<file> | dart format --output=none --set-exit-if-changed` が失敗するものが該当する）。上記が見るのは Dart のみなので、`ios/`・`android/` を変えたときは実機・実アプリで確認し、確認できなかったことは PR に書く。

## API 契約

- 正本は `stargazy-xyz/feedpulse-web` の `apps/ingest` と `packages/shared/src/native/fixtures/contract.json`。`test/fixtures/contract.json` はその複製で、`test/client_test.dart` がサーバーのモックとして読む
- fixture をこのリポジトリで編集しない。API が変わるときは web 側を直してから複製を差し替える
- 契約テストが落ちたら、テストや fixture を合わせて通すのではなく、web 側の契約との差を先に確認する

## リリース

手順は [RELEASING.md](RELEASING.md)。`dart pub publish` と tag の push はメンテナだけが行う（pub.dev への公開は取り消せない）。エージェントは `pubspec.yaml` の `version` と `CHANGELOG.md` の更新、PR までを担当し、公開・tag 付けはしない。

## 常時守ること（最小ダイジェスト）

- 推測で実装しない。仕様・挙動が不明なときはコードと README で確認するか、ユーザーへ確認する
- 依頼されたスコープを超えて変更しない。範囲外の問題は報告にとどめる
- force-push 禁止、rebase 禁止、`git commit --no-verify` 禁止。`main` への取り込みは merge
- 秘密値・署名鍵・証明書・プロビジョニングプロファイルをコミットしない
- 本番環境・本番データには接続しない
- タグ付けと公開（リリース）はメンテナだけが行う。エージェントはタグを打たず、公開しない
- PR 本文に `Closes` / `Fixes` / `Resolves` を勝手に書かない（Issue のクローズはメンテナが判断する）
- PR の merge は `.agents/rules/worktree-pr-merge.md` に従う。未対応の PR コメントやブロッキング指摘が残るとき、本番デプロイ・課金ジョブの起動・第三者リソースや認証情報の変更を伴うときは merge せず報告する。このファイルに追加の停止条件があれば併せて守る

## 状況別に読むルール

規則の本文は `.agents/rules/` にある。`CLAUDE.md` の `@AGENTS.md` では読み込まれず、Codex など他のエージェントも自動では読まないので、次の状況になったら自分で該当ファイルを読む。

- ブランチを切る・コミットする・push する、Issue・PR・コミットメッセージを書く前: `.agents/rules/git-workflow.md`
- 変更を終えてコミット・PR 作成に進むとき（PR 本文を書く前を含む）: `.agents/rules/delivery-and-pr.md`
- 秘密値・認証情報・本番環境・本番データに関わる作業の前: `.agents/rules/secrets-and-safety.md`
- コードやファイルを広く検索・探索する前、サブエージェントへ委譲する前: `.agents/rules/context-saving.md`
- PR の merge の可否を判断するとき、作業を終えて worktree を片付けるとき: `.agents/rules/worktree-pr-merge.md`
- docs・README・仕様書を書く・直す前: `.agents/rules/spec-docs.md`
- コードレビュー（ocr）を実行する前: `.agents/rules/code-review.md` と `.agents/rules/code-review-excluded-files.md`

## 質問の形式

- 不明点が判断・実装に影響するなら、必ずユーザーに確認する。質問は1つずつ、ボタン、ラジオボタン、チェックボックスなど、タップで回答できる選択式で行う。

## ocr のレビュー担当

ocr のコードレビュー（自分の差分の確認、PR のレビュー、指摘の修正後の再確認）に入る前に読む: `.agents/rules/ocr-cross-review.md`。プロバイダーモードと ocr の対象外の文書は、ローカル実行では Claude Code の実装を Codex CLI の `gpt-6.1-terra`、Codex の実装を Claude Code CLI の `claude-sonnet-5-6` がレビューする。この割り当てはグローバル設定や他の記述より優先する。クラウド実行のときと、相手の CLI が使えないときは、同系統の現行担当で代替し、理由を報告する。
