import Foundation

/// App Attest の鍵破棄判定（iOS SDK の `AppAttestProvider.isInvalidKey` と同じ）。
enum AppAttestKeyPolicy {
    /// `DCError.invalidKey`（code 3）のときだけ、保存済み鍵を捨てて作り直す。
    static func isInvalidKey(_ error: Error?) -> Bool {
        guard let error else { return false }
        let e = error as NSError
        return e.domain == "com.apple.devicecheck.error" && e.code == 3
    }
}