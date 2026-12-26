import 'package:flutter_test/flutter_test.dart';

/// `ios/Classes/AppAttestKeyPolicy.swift` と同じ判定（DCError.invalidKey のみ鍵を破棄）。
bool isInvalidAppAttestKey({required String domain, required int code}) =>
    domain == 'com.apple.devicecheck.error' && code == 3;

void main() {
  test('invalidKey（code 3）だけが保存鍵の破棄対象', () {
    expect(
      isInvalidAppAttestKey(domain: 'com.apple.devicecheck.error', code: 3),
      isTrue,
    );
    expect(
      isInvalidAppAttestKey(domain: 'com.apple.devicecheck.error', code: 0),
      isFalse,
    );
    expect(isInvalidAppAttestKey(domain: 'other.domain', code: 3), isFalse);
  });
}
