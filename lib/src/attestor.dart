import 'package:flutter/services.dart';

import 'errors.dart';

/// 端末・アプリの情報。
class AppEnvironment {
  const AppEnvironment({
    required this.platform,
    required this.appId,
    required this.os,
    required this.timezone,
    this.appVersion,
    this.appBuild,
  });

  /// `ios` または `android`。
  final String platform;

  /// iOS は bundle ID、Android は package name。
  final String appId;

  /// 例: `iOS 18.1` / `Android 15`。
  final String os;

  /// IANA タイムゾーン名。
  final String timezone;

  /// アプリのバイナリ版（iOS: CFBundleShortVersionString、Android: versionName）。取れなければ null。
  final String? appVersion;

  /// アプリのビルド番号（iOS: CFBundleVersion、Android: versionCode）。取れなければ null。
  final String? appBuild;
}

/// アプリ証明の取得を抽象化する。既定は [NativeAppAttestor]
/// （iOS: App Attest、Android: Play Integrity）。単体テストや独自方式では差し替える。
abstract interface class AppAttestor {
  Future<AppEnvironment> environment();

  /// サーバー発行の [challenge] に対する `POST /v1/native/session` の `attestation` を返す。
  /// 失敗は [FeedpulseException]（[FeedpulseErrorCode.attestationUnavailable]）。
  Future<Map<String, Object?>> attest(String challenge);

  /// `POST /v1/native/session` が成功したときに呼ばれる。iOS はここで端末鍵 ID を確定保存する
  /// （サーバー未登録の鍵を残さないため）。
  Future<void> commit();

  /// 保存している証明用の状態（iOS の端末鍵 ID）を捨てる。
  /// サーバーが `attestation_failed` を返したときに呼ばれる。
  Future<void> reset();
}

const _channelName = 'dev.feedpulse/native';

/// このパッケージのネイティブ実装（MethodChannel）。
/// iOS は App Attest、Android は Play Integrity（classic request。nonce = challenge）。
class NativeAppAttestor implements AppAttestor {
  NativeAppAttestor({MethodChannel? channel})
    : channel = channel ?? const MethodChannel(_channelName);

  final MethodChannel channel;

  @override
  Future<AppEnvironment> environment() async {
    try {
      final m = await channel.invokeMapMethod<String, Object?>('environment');
      final platform = m?['platform'];
      final appId = m?['appId'];
      final os = m?['os'];
      final timezone = m?['timezone'];
      if (platform is! String ||
          appId is! String ||
          os is! String ||
          timezone is! String) {
        throw const FeedpulseException(
          FeedpulseErrorCode.attestationUnavailable,
          message: 'environment の応答が不正',
        );
      }
      if (appId.trim().isEmpty) {
        throw const FeedpulseException(
          FeedpulseErrorCode.attestationUnavailable,
          message: 'appId（bundle ID / package name）が空',
        );
      }
      return AppEnvironment(
        platform: platform,
        appId: appId,
        os: os,
        timezone: timezone,
        appVersion: _optionalString(m?['appVersion']),
        appBuild: _optionalString(m?['appBuild']),
      );
    } on PlatformException catch (e) {
      throw _unavailable(e);
    } on MissingPluginException catch (e) {
      throw _noNative(e);
    } on TypeError catch (e) {
      throw _badReply(e);
    }
  }

  @override
  Future<Map<String, Object?>> attest(String challenge) async {
    try {
      final m = await channel.invokeMapMethod<String, Object?>('attest', {
        'challenge': challenge,
      });
      if (m == null) {
        throw const FeedpulseException(
          FeedpulseErrorCode.attestationUnavailable,
          message: 'attest の応答が空',
        );
      }
      return m;
    } on PlatformException catch (e) {
      throw _unavailable(e);
    } on MissingPluginException catch (e) {
      throw _noNative(e);
    } on TypeError catch (e) {
      throw _badReply(e);
    }
  }

  @override
  Future<void> commit() async {
    try {
      await channel.invokeMethod<void>('commitAttestation');
    } on PlatformException {
      // 確定できなくても次回は鍵を作り直すだけ。
    } on MissingPluginException {
      // ネイティブ実装が無い環境では確定する状態が無い。
    }
  }

  @override
  Future<void> reset() async {
    try {
      await channel.invokeMethod<void>('resetAttestation');
    } on PlatformException {
      // 掃除に失敗しても次回の証明で再度試す。
    } on MissingPluginException {
      // ネイティブ実装が無い環境では捨てる状態が無い。
    }
  }

  FeedpulseException _noNative(MissingPluginException e) => FeedpulseException(
    FeedpulseErrorCode.attestationUnavailable,
    message: 'この環境はネイティブ実装が無い（iOS / Android のみ対応）: ${e.message}',
    cause: e,
  );

  FeedpulseException _badReply(Object e) => FeedpulseException(
    FeedpulseErrorCode.attestationUnavailable,
    message: 'ネイティブ実装の応答が不正',
    cause: e,
  );

  FeedpulseException _unavailable(PlatformException e) => FeedpulseException(
    FeedpulseErrorCode.attestationUnavailable,
    message: '${e.code}: ${e.message}',
    cause: e,
  );
}

String? _optionalString(Object? v) =>
    v is String && v.trim().isNotEmpty ? v : null;

/// ローカル開発専用。サーバーが `NATIVE_ATTEST_INSECURE_DEV=true`（`env.dev`）のときだけ通る。
/// 本番では `attestation_failed` になる。
class DevInsecureAttestor implements AppAttestor {
  DevInsecureAttestor({
    required this.platform,
    required this.appId,
    this.os = 'dev',
    this.timezone = 'UTC',
    this.appVersion,
    this.appBuild,
  });

  final String platform;
  final String appId;
  final String os;
  final String timezone;
  final String? appVersion;
  final String? appBuild;

  @override
  Future<AppEnvironment> environment() async => AppEnvironment(
    platform: platform,
    appId: appId,
    os: os,
    timezone: timezone,
    appVersion: appVersion,
    appBuild: appBuild,
  );

  @override
  Future<Map<String, Object?>> attest(String challenge) async => {
    'type': 'dev_insecure',
  };

  @override
  Future<void> commit() async {}

  @override
  Future<void> reset() async {}
}
