import Foundation
import CloudKit

/// An atomic batch reports collateral failures as well as the record that actually failed.
/// Prefer that cause; dictionary iteration order must not determine the user-facing error.
public enum CloudKitFailure {
    public static func retryDelay(_ error:Error,attempt:Int)->Double? {
        guard let cloud=primary([error]) as? CKError,[.networkFailure,.networkUnavailable,.serviceUnavailable,.requestRateLimited,.zoneBusy].contains(cloud.code) else{return nil}
        let fallback=min(240,pow(2,Double(max(0,min(attempt,7))))*2)
        let wrapper=error as? CKError
        let specified=cloud.retryAfterSeconds ?? (cloud.userInfo[CKErrorRetryAfterKey] as? NSNumber)?.doubleValue ?? wrapper?.retryAfterSeconds ?? (wrapper?.userInfo[CKErrorRetryAfterKey] as? NSNumber)?.doubleValue
        guard let specified,specified.isFinite,specified>=0 else{return fallback}
        return max(fallback,specified)
    }
    public static func diagnostic(_ error:Error)->String? {
        guard let cloud=primary([error]) as? CKError else{return nil}
        return "CK-\(cloud.code.rawValue)"
    }
    public static func primary(_ errors:[Error])->Error? {
        let expanded=errors.flatMap {error -> [Error] in
            guard let children=(error as? CKError)?.partialErrorsByItemID, !children.isEmpty else{return [error]}
            return children.keys.sorted{String(describing:$0)<String(describing:$1)}.compactMap{children[$0]}.flatMap{child in [primary([child]) ?? child]}
        }
        return expanded.first {error in
            guard let code=(error as? CKError)?.code else{return true}
            return code != .batchRequestFailed && code != .partialFailure
        } ?? expanded.first
    }
}
