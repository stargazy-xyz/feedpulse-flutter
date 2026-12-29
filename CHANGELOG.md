## 未リリース

- `refreshConfig` が通信失敗しても、メモリ上の fresh な config を誤って `isStale` にしない。
- 並行 `refreshConfig` で、進行中のより新しい取得があっても、成功した取得が `_config` の stale 状態を更新できる。
- ディスクキャッシュの書き込みは `fetchedAt` が既存より新しいときだけ行う（並行・複数クライアントでの巻き戻しを抑える）。
- ターゲット解決: `View` 単位の Element ルートを使う。`RenderFeedpulseTarget` は Element マップに無くても `id` / `rect` を返す。
- `FeedpulseTargetPicker`: 未マウントの context を拒否し、オーバーレイ破棄時に `cancel` する。
- `validateFields`: アップロード ID の UUID を大文字小文字どちらも受理。`rating` の下限は `min` 定義に従う（省略時は 1）。
- `NativeAppAttestor`: 空の `appId` を `attestationUnavailable` として明確化。
- Android: Play Integrity の MethodChannel 応答をメインスレッドで返す。`storeRead` / `storeWrite` の引数検証。

## 0.3.2

- `FeedpulseTargetLimits.maxPath` を 0 以下にすると、ピッカーが例外で該当箇所を返さない問題を修正（`path` を省く。`FeedpulseTarget` の `id` がある要素は、`id` が上限超過で省かれる場合も他の項目を返す）。
- 128（UTF-16）を超える `target.id` を、切り詰めずに省くように変更（他の項目は送る）。`FeedpulseTargetLimits.maxId` を小さくした場合は、その値を超えると省く。
- 並行する `refreshConfig` で、より新しい取得が進行中でも、先に通信に成功した呼び出しは取得した設定を返す（古いキャッシュを返さない）。公開状態を更新するのは最新の取得だけ。

## 0.3.1

- `http` / `https` 以外の scheme に見える `target.screen`（`Settings:Profile` など）を省くように修正（送るとサーバーが `target` ごと捨てる）。
- URL 形（`http(s)://`・`/` 始まり）の `target.screen` を SDK で 512 に切らないように修正（サーバーのマスク後に切られる）。2048 を超える場合は `screen` を省く。この上限は `FeedpulseTargetLimits.serverMaxUrlScreen`（URL 形には `maxScreen` を適用しない）。

## 0.3.0

- **必要な Flutter の下限を 3.47.5 から 3.50.2（Dart 3.14.2）に変更。**
- **iOS の最低バージョンを 14.0 から 15.0 に変更。**
- **Android は利用側アプリに Android Gradle Plugin 9 以上（組み込み Kotlin）が必要。**`play:integrity` を 1.6.0 に更新。
- リポジトリの URL を `stargazy-xyz/feedpulse-flutter` に変更。

## 0.2.0

- 送信に `context.app`（`version` / `build` / `environment` / `sdk`）を追加。`Feedpulse.configure` に任意の `appVersion` / `appBuild` / `environment` を追加（版は省略するとネイティブから自動取得）。`AppEnvironment` と `DevInsecureAttestor` に任意の引数 `appVersion` / `appBuild` を追加。
- `RetryPolicy.maxRetries` の既定を 3 から 2 に変更。送信は初回と合わせて最大 3 回試行する（iOS と同じ）。
- `validateFields` が `image` / `file` ブロックのアップロード ID（小文字 UUID の配列）の形式・重複・個数（`maxFiles`）を検証する（サーバーと同じ規則）。
- **必要な Flutter の下限を 3.22.0 から 3.47.5 に変更。**
- `validateFields` の規則をサーバーに揃える（定義に無いキーは無視、制御文字と前後の空白を除いた値で判定、文字数の既定上限など）。
- 該当箇所ピッカー: `target.id` の上限を 128 にする。`screen` / `path` / `label` もサーバーの上限に切り詰める。自動生成する `path` に `ValueKey` の値を含めない。
- セッションの期限を、応答の `Date` ヘッダーで端末の時刻のずれを補正して判定する。
- 本文が JSON でない 429 を `rateLimited` として扱う。
- ネイティブ実装が無い環境や応答が不正な場合は、`FeedpulseException` を返す。
- 保存値の読み書きに失敗しても、次回の再試行と取得した設定の利用ができるように修正。
- `configure` はホストが空の `baseUrl` を拒否する。

## 0.1.0

- SDK 本体を追加: `Feedpulse.configure` / `refreshConfig` / `submit` / `identify`、`FeedpulseException`（契約のエラーコード）。
- アプリ証明を追加: iOS は App Attest、Android は Play Integrity（プラグインとして `ios/` `android/` を追加）。`POST /v1/native/session` のセッションを 900 秒キャッシュし、期限前に更新。
- `GET /v1/config` の取得とローカルキャッシュ（失敗時は前回値）、項目定義に基づくクライアント側検証。
- `POST /v1/submit`: 冪等キー、再送（バックオフ、429 は `Retry-After` を尊重）、`context.auto.target` / `context.identity` / `context.custom`。
- 既存のピッカー API（`FeedpulseTarget` / `FeedpulseTargetPicker`）は変更なし。
- 実機の App Attest / Play Integrity は未検証。

## 0.0.1

- 該当箇所ピッカー（FeedpulseTarget / FeedpulseTargetPicker）を追加。
