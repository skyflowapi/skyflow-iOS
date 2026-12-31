/*
 * Copyright (c) 2022 Skyflow
*/

// Valid JSON of an unexpected shape must surface as an error, never trap on a cast.

import XCTest
@testable import Skyflow
@testable import SkyflowCore

final class skyflow_iOS_malformedResponseTests: XCTestCase {
    let bodies = ["[]", "\"text\"", "null", "{}", "{\"error\": \"text\"}", "{\"error\": {\"message\": 42}}"]
    let nonDictionaryBodies = ["[]", "\"text\"", "null"]
    let client = APIClient(vaultID: "vault", vaultURL: "https://example.org/", tokenProvider: DemoTokenProvider())
    let callback = DemoAPICallback(expectation: XCTestExpectation())
    let insertRecords: [String: Any] = ["records": [["table": "table", "fields": ["field": "value"]]]]

    func httpResponse(_ code: Int) -> HTTPURLResponse {
        return HTTPURLResponse(url: URL(string: "https://example.org")!, statusCode: code, httpVersion: nil, headerFields: ["x-request-id": "RID"])!
    }

    func testInsertErrorBody() {
        let insert = InsertAPICallback(callback: callback, apiClient: client, records: insertRecords,
                                       options: ICOptions(tokens: false), contextOptions: ContextOptions())
        for body in bodies {
            XCTAssertThrowsError(try insert.processResponse(data: Data(body.utf8), response: httpResponse(500), error: nil)) { error in
                XCTAssertEqual((error as NSError).code, 500)
                XCTAssertEqual(error.localizedDescription, body)
            }
        }
        // Not valid UTF-8
        XCTAssertThrowsError(try insert.processResponse(data: Data([0xFF, 0xFE]), response: httpResponse(500), error: nil)) { error in
            XCTAssertEqual((error as NSError).code, 500)
        }
    }

    func testCollectBodies() throws {
        let collect = CollectAPICallback(callback: callback, apiClient: client, records: insertRecords,
                                         options: ICOptions(tokens: false), contextOptions: ContextOptions())
        for body in bodies {
            let data = Data(body.utf8)
            let insertError = try collect.processResponse(data: data, response: httpResponse(500), error: nil)["error"] as? [String: Any]
            XCTAssertEqual(insertError?["code"] as? Int, 500)
            let updateError = try collect.processUpdateResponse(data: data, response: httpResponse(500), error: nil, table: "table")["error"] as? [String: Any]
            XCTAssertEqual(updateError?["code"] as? Int, 500)
        }
        for body in nonDictionaryBodies {
            XCTAssertThrowsError(try collect.processUpdateResponse(data: Data(body.utf8), response: httpResponse(200), error: nil, table: "table"))
        }
    }

    func testRevealErrorBody() throws {
        let record = RevealRequestRecord(token: "token", redaction: "PLAIN_TEXT")
        let reveal = RevealAPICallback(callback: callback, apiClient: client, connectionUrl: "https://example.org",
                                       records: [record], contextOptions: ContextOptions())
        for body in bodies {
            let (success, failure) = try reveal.processResponse(record: record, data: Data(body.utf8), response: httpResponse(500), error: nil)
            XCTAssertNil(success)
            XCTAssertEqual(failure?.id, "token")
            XCTAssertEqual(failure?.error.code, 500)
        }
    }

    func testGetBodies() throws {
        let record = GetRecord(ids: ["id"], table: "table", redaction: "PLAIN_TEXT")
        let get = GetAPICallback(callback: callback, apiClient: client, connectionUrl: "https://example.org",
                                 records: [record], getOptions: GetOptions(), contextOptions: ContextOptions())
        for body in bodies {
            let entry = try get.constructApiError(record: record, Data(body.utf8), httpResponse(500))
            XCTAssertEqual(entry["ids"] as? [String], ["id"])
            // Objects without a usable message have never carried an "error" entry.
            XCTAssertEqual((entry["error"] as? NSError)?.code, nonDictionaryBodies.contains(body) ? 500 : nil)
        }
        for body in nonDictionaryBodies {
            XCTAssertThrowsError(try get.processResponse(record: record, Data(body.utf8)))
        }
    }

    func testGetByIdBodies() throws {
        let record = GetByIdRecord(ids: ["id"], table: "table", redaction: "PLAIN_TEXT")
        let getById = RevealByIDAPICallback(callback: callback, apiClient: client, connectionUrl: "https://example.org",
                                            records: [record], contextOptions: ContextOptions())
        for body in bodies {
            let entry = try getById.constructApiError(record: record, Data(body.utf8), httpResponse(500))
            XCTAssertEqual(entry["ids"] as? [String], ["id"])
            // Objects without a usable message have never carried an "error" entry.
            XCTAssertEqual((entry["error"] as? NSError)?.code, nonDictionaryBodies.contains(body) ? 500 : nil)
        }
        for body in nonDictionaryBodies {
            XCTAssertThrowsError(try getById.processResponse(record: record, Data(body.utf8)))
        }
    }

    func testRevealValueCallbackSkipsMalformedRecords() {
        let response: [String: Any] = ["records": ["text", ["value": "no token"], ["token": 42], ["token": "token1", "value": "John"]]]
        let revealCallback = RevealValueCallback(callback: callback, revealElements: [], contextOptions: ContextOptions())

        revealCallback.onSuccess(response)
        XCTAssertEqual(callback.data["success"] as? [[String: String]], [["token": "token1"]])

        callback.data = [:]
        revealCallback.onFailure(response)
        XCTAssertEqual(callback.data["success"] as? [[String: String]], [["token": "token1"]])
    }

    func testRevealValueCallbackNonDictionaryResponseFails() {
        let revealCallback = RevealValueCallback(callback: callback, revealElements: [], contextOptions: ContextOptions())
        revealCallback.onSuccess("not a dictionary")

        let errors = callback.data["errors"] as? [[String: Any]]
        XCTAssertEqual((errors?.first?["error"] as? NSError)?.localizedDescription, "Malformed reveal response")
    }
}
