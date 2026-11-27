import XCTest
import CloudKit
@testable import InvestCore
final class CloudKitFailureTests:XCTestCase {
    func testAtomicCollateralDoesNotHideMissingSchema() {
        let collateral=CKError(.batchRequestFailed)
        let cause=CKError(.invalidArguments,userInfo:[NSLocalizedDescriptionKey:"Cannot create new type cloudkit.share in production schema"])
        for errors:[Error] in [[collateral,cause],[cause,collateral]] {
            XCTAssertEqual((CloudKitFailure.primary(errors) as? CKError)?.code,.invalidArguments)
        }
        let batch=CKError(.partialFailure,userInfo:[CKPartialErrorsByItemIDKey:["root":collateral,"share":cause]])
        XCTAssertEqual((CloudKitFailure.primary([batch]) as? CKError)?.code,.invalidArguments)
    }
    func testConcurrentRootChangeSurvivesAtomicWrapper() {
        let batch=CKError(.partialFailure,userInfo:[CKPartialErrorsByItemIDKey:["root":CKError(.serverRecordChanged),"share":CKError(.batchRequestFailed)]])
        XCTAssertEqual((CloudKitFailure.primary([batch]) as? CKError)?.code,.serverRecordChanged)
        XCTAssertNil(CloudKitFailure.primary([]))
    }
    func testRetryAfterSurvivesPartialFailureWrapperAndInvalidValuesDoNotCrash() {
        let wrapper=CKError(.partialFailure,userInfo:[CKPartialErrorsByItemIDKey:["chunk":CKError(.requestRateLimited)],CKErrorRetryAfterKey:45])
        XCTAssertEqual(CloudKitFailure.retryDelay(wrapper,attempt:0),45)
        XCTAssertEqual(CloudKitFailure.retryDelay(CKError(.networkFailure,userInfo:[CKErrorRetryAfterKey:Double.infinity]),attempt:0),2)
        XCTAssertEqual(CloudKitFailure.retryDelay(CKError(.networkFailure,userInfo:[CKErrorRetryAfterKey:-1]),attempt:1),4)
        XCTAssertNil(CloudKitFailure.retryDelay(CKError(.quotaExceeded),attempt:0))
    }
}
