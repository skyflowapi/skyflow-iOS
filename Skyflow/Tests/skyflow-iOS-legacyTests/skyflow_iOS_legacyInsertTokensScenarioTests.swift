/*
 * Copyright (c) 2022 Skyflow
*/

// Insert / upsert / update scenarios for the tokens-on-POST batch request: request body shape,
// per-record token mapping, error status mapping, and insert + update merged in one collect.

import XCTest
@testable import Skyflow
@testable import SkyflowCore

final class skyflow_iOS_legacyInsertTokensScenarioTests: XCTestCase {

    private let vaultURL = "https://vault.mock.invalid/"

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    // The legacy callbacks build URLSession(configuration: .default) internally, which ignores
    // URLProtocol.registerClass, so the default configuration is swapped to carry MockURLProtocol.
    private func withMockedDefaultSession(_ body: () -> Void) {
        let original = class_getClassMethod(URLSessionConfiguration.self, NSSelectorFromString("defaultSessionConfiguration"))!
        let mocked = class_getClassMethod(URLSessionConfiguration.self, #selector(URLSessionConfiguration.mockedDefaultSessionConfiguration))!
        method_exchangeImplementations(original, mocked)
        defer { method_exchangeImplementations(original, mocked) }
        body()
    }

    private func apiClient() -> APIClient {
        APIClient(vaultID: "vault_id", vaultURL: vaultURL, tokenProvider: DemoTokenProvider())
    }

    private func response(_ request: URLRequest, status: Int, headers: [String: String]? = nil) -> HTTPURLResponse {
        HTTPURLResponse(url: request.url ?? URL(string: vaultURL)!, statusCode: status, httpVersion: nil, headerFields: headers)!
    }

    private func httpResponse(status: Int, headers: [String: String]? = nil) -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: vaultURL)!, statusCode: status, httpVersion: nil, headerFields: headers)!
    }

    // URLRequest.httpBody is nil inside a URLProtocol; the body arrives as a stream.
    private func bodyJSON(_ request: URLRequest) -> [String: Any] {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                data.append(buffer, count: read)
            }
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    // MARK: - Request body

    func testConstructBatchRequestBodyTwoTablesWithUpsertOnlyForOneTable() {
        let records: [String: Any] = ["records": [
            ["table": "cards", "fields": ["card_number": "4111111111111111", "name": "john"]],
            ["table": "people", "fields": ["email": "a@b.com"]]
        ]]
        let options = ICOptions(tokens: true, upsert: [["table": "cards", "column": "card_number"]])

        let postPayload = apiClient().constructBatchRequestBody(records: records, options: options)["records"] as! [[String: Any]]

        XCTAssertEqual(postPayload.count, 2)
        XCTAssertEqual(postPayload[0]["tableName"] as? String, "cards")
        XCTAssertEqual(postPayload[0]["upsert"] as? String, "card_number")
        XCTAssertEqual(postPayload[0]["tokenization"] as? Bool, true)
        XCTAssertEqual(postPayload[1]["tableName"] as? String, "people")
        XCTAssertNil(postPayload[1]["upsert"])
        XCTAssertEqual(postPayload[1]["tokenization"] as? Bool, true)
        XCTAssertTrue(postPayload.allSatisfy { $0["method"] as? String == "POST" })
    }

    func testConstructBatchRequestBodyUpsertBatchKeepsOneOpPerRecordInOrder() {
        let records: [String: Any] = ["records": [
            ["table": "cards", "fields": ["card_number": "4111111111111111", "name": "new", "expiry": "12/30"]],
            ["table": "cards", "fields": ["card_number": "5555555555554444", "name": "existing"]]
        ]]
        let options = ICOptions(tokens: true, upsert: [["table": "cards", "column": "card_number"]])

        let postPayload = apiClient().constructBatchRequestBody(records: records, options: options)["records"] as! [[String: Any]]

        XCTAssertEqual(postPayload.count, 2)
        XCTAssertEqual((postPayload[0]["fields"] as? [String: String])?["name"], "new")
        XCTAssertEqual((postPayload[1]["fields"] as? [String: String])?["name"], "existing")
        for op in postPayload {
            XCTAssertEqual(op["method"] as? String, "POST")
            XCTAssertEqual(op["upsert"] as? String, "card_number")
            XCTAssertEqual(op["tokenization"] as? Bool, true)
        }
    }

    // MARK: - Response mapping

    func testUpsertOfExistingRowReturnsOnlyTheTokensTheVaultSent() throws {
        let records: [String: Any] = ["records": [
            ["table": "cards", "fields": ["card_number": "4111111111111111", "name": "new", "expiry": "12/30"]],
            ["table": "cards", "fields": ["card_number": "5555555555554444", "name": "existing"]]
        ]]
        let body: [String: Any] = ["responses": [
            ["records": [["skyflow_id": "sid-new", "tokens": ["card_number": "tok-cn-1", "name": "tok-n-1", "expiry": "tok-e-1"]]]],
            ["records": [["skyflow_id": "sid-existing", "tokens": ["card_number": "tok-cn-2", "name": "tok-n-2"]]]]
        ]]
        let data = try JSONSerialization.data(withJSONObject: body)

        let collect = CollectAPICallback(callback: DemoAPICallback(expectation: XCTestExpectation()), apiClient: apiClient(),
                                         records: records, options: ICOptions(tokens: true), contextOptions: ContextOptions())
        let insert = InsertAPICallback(callback: DemoAPICallback(expectation: XCTestExpectation()), apiClient: apiClient(),
                                       records: records, options: ICOptions(tokens: true), contextOptions: ContextOptions())

        for result in [try collect.getCollectResponseBody(data: data), try insert.getCollectResponseBody(data: data)] {
            let out = result["records"] as! [[String: Any]]
            XCTAssertEqual(out.count, 2)
            XCTAssertEqual(out[0]["fields"] as? [String: String],
                           ["card_number": "tok-cn-1", "name": "tok-n-1", "expiry": "tok-e-1", "skyflow_id": "sid-new"])
            XCTAssertEqual(out[1]["fields"] as? [String: String],
                           ["card_number": "tok-cn-2", "name": "tok-n-2", "skyflow_id": "sid-existing"])
        }
    }

    func testSavedRecordWithoutTokensStillReturnsSkyflowId() throws {
        let records: [String: Any] = ["records": [
            ["table": "cards", "fields": ["name": "a"]],
            ["table": "cards", "fields": ["name": "b"]],
            ["table": "people", "fields": ["email": "c"]]
        ]]
        let body: [String: Any] = ["responses": [
            ["records": [["skyflow_id": "sid-missing"]]],
            ["records": [["skyflow_id": "sid-null", "tokens": NSNull()]]],
            ["records": [["skyflow_id": "sid-empty", "tokens": [String: Any]()]]]
        ]]
        let data = try JSONSerialization.data(withJSONObject: body)
        let collect = CollectAPICallback(callback: DemoAPICallback(expectation: XCTestExpectation()), apiClient: apiClient(),
                                         records: records, options: ICOptions(tokens: true), contextOptions: ContextOptions())
        let insert = InsertAPICallback(callback: DemoAPICallback(expectation: XCTestExpectation()), apiClient: apiClient(),
                                       records: records, options: ICOptions(tokens: true), contextOptions: ContextOptions())

        for result in [try collect.getCollectResponseBody(data: data), try insert.getCollectResponseBody(data: data)] {
            let out = result["records"] as! [[String: Any]]
            XCTAssertEqual(out.count, 3)
            XCTAssertEqual(out.map { $0["fields"] as? [String: String] },
                           [["skyflow_id": "sid-missing"], ["skyflow_id": "sid-null"], ["skyflow_id": "sid-empty"]])
            XCTAssertEqual(out.map { $0["table"] as? String }, ["cards", "cards", "people"])
        }
    }

    // MARK: - Error status mapping

    // Body the vault returns for a POST with tokenization when the role lacks tokenization permission.
    private let insufficientPermissionsBody = Data("""
        {
          "error": {
            "grpc_code": 7,
            "http_code": 403,
            "message": "Insert failed. Insufficient permissions. Verify your account permissions.",
            "http_status": "Forbidden",
            "details": []
          }
        }
        """.utf8)
    private let insufficientPermissionsMessage =
        "Insert failed. Insufficient permissions. Verify your account permissions. - request-id: RID"

    func testCollectProcessResponseMaps403WithMessageAndRequestId() throws {
        let callback = CollectAPICallback(callback: DemoAPICallback(expectation: XCTestExpectation()), apiClient: apiClient(),
                                          records: ["records": [["table": "cards", "fields": ["name": "john"]]]],
                                          options: ICOptions(tokens: true), contextOptions: ContextOptions())

        let result = try callback.processResponse(data: insufficientPermissionsBody,
                                                  response: httpResponse(status: 403, headers: ["x-request-id": "RID"]), error: nil)

        let error = result["error"] as? [String: Any]
        XCTAssertEqual(error?["code"] as? Int, 403)
        XCTAssertEqual(error?["message"] as? String, insufficientPermissionsMessage)
    }

    func testCollectProcessResponseMaps400DuplicateWithMessage() throws {
        let callback = CollectAPICallback(callback: DemoAPICallback(expectation: XCTestExpectation()), apiClient: apiClient(),
                                          records: ["records": [["table": "cards", "fields": ["card_number": "4111111111111111"]]]],
                                          options: ICOptions(tokens: true), contextOptions: ContextOptions())
        let data = try JSONSerialization.data(withJSONObject: ["error": ["message": "Duplicate value for unique column"]])

        let result = try callback.processResponse(data: data, response: httpResponse(status: 400), error: nil)

        let error = result["error"] as? [String: Any]
        XCTAssertEqual(error?["code"] as? Int, 400)
        XCTAssertEqual(error?["message"] as? String, "Duplicate value for unique column")
    }

    func testInsertProcessResponseThrows403And400AsAPIErrors() throws {
        let callback = InsertAPICallback(callback: DemoAPICallback(expectation: XCTestExpectation()), apiClient: apiClient(),
                                         records: ["records": [["table": "cards", "fields": ["name": "john"]]]],
                                         options: ICOptions(tokens: true), contextOptions: ContextOptions())
        let duplicateBody = try JSONSerialization.data(withJSONObject: ["error": ["message": "Duplicate value for unique column"]])
        let cases: [(status: Int, body: Data, message: String)] = [
            (403, insufficientPermissionsBody, insufficientPermissionsMessage),
            (400, duplicateBody, "Duplicate value for unique column - request-id: RID")
        ]
        for (status, body, message) in cases {
            XCTAssertThrowsError(try callback.processResponse(data: body, response: httpResponse(status: status, headers: ["x-request-id": "RID"]), error: nil)) { error in
                XCTAssertEqual((error as NSError).code, status)
                XCTAssertEqual(error.localizedDescription, message)
            }
        }
    }

    // MARK: - Insert + update in one collect

    private func mixedRecords(updateSkyflowID: String) -> [String: Any] {
        [
            "records": [["table": "cards", "fields": ["card_number": "4111111111111111", "name": "new", "expiry": "12/30"]]],
            "update": ["key1": ["table": "cards", "skyflowID": updateSkyflowID, "fields": ["name": "renamed"]]]
        ]
    }

    private func runMixedCollect(updateSkyflowID: String, putHandler: @escaping (URLRequest) -> (HTTPURLResponse, Data)) -> (DemoAPICallback, [URLRequest]) {
        var seen: [URLRequest] = []
        let lock = NSLock()
        MockURLProtocol.requestHandler = { request in
            lock.lock(); seen.append(request); lock.unlock()
            if request.httpMethod == "PUT" {
                return putHandler(request)
            }
            let body: [String: Any] = ["responses": [
                ["records": [["skyflow_id": "sid-new", "tokens": ["card_number": "tok-cn", "name": "tok-n", "expiry": "tok-e"]]]]
            ]]
            return (self.response(request, status: 200), try JSONSerialization.data(withJSONObject: body))
        }
        let expectation = XCTestExpectation(description: "mixed collect")
        let callback = DemoAPICallback(expectation: expectation)
        let apiCallback = CollectAPICallback(callback: callback, apiClient: apiClient(), records: mixedRecords(updateSkyflowID: updateSkyflowID),
                                             options: ICOptions(tokens: true), contextOptions: ContextOptions())

        withMockedDefaultSession {
            apiCallback.onSuccess("token")
            wait(for: [expectation], timeout: 10.0)
        }
        return (callback, seen)
    }

    func testInsertAndUpdateInOneCollectReturnsBothWithTokens() {
        let (callback, requests) = runMixedCollect(updateSkyflowID: "sid-existing") { request in
            let body: [String: Any] = ["skyflow_id": "sid-existing", "tokens": ["name": "tok-renamed"]]
            return (self.response(request, status: 200), try! JSONSerialization.data(withJSONObject: body))
        }

        XCTAssertNil(callback.data["errors"])
        let records = callback.data["records"] as? [[String: Any]] ?? []
        guard records.count == 2 else {
            return XCTFail("expected insert and update records, got \(callback.data)")
        }
        XCTAssertEqual(records[0]["fields"] as? [String: String],
                       ["card_number": "tok-cn", "name": "tok-n", "expiry": "tok-e", "skyflow_id": "sid-new"])
        XCTAssertEqual(records[1]["fields"] as? [String: String], ["name": "tok-renamed", "skyflow_id": "sid-existing"])
        XCTAssertEqual(records[1]["table"] as? String, "cards")

        XCTAssertEqual(requests.count, 2)
        let post = requests.first { $0.httpMethod == "POST" }
        let postOps = post.map { bodyJSON($0)["records"] as? [[String: Any]] ?? [] } ?? []
        XCTAssertEqual(postOps.count, 1)
        XCTAssertEqual(postOps.first?["tokenization"] as? Bool, true)
        XCTAssertFalse(postOps.contains { $0["method"] as? String == "GET" })
        XCTAssertEqual(requests.first { $0.httpMethod == "PUT" }?.url?.path, "/v1/vaults/vault_id/cards/sid-existing")
    }

    func testInsertAndUpdateWithUnknownSkyflowIdReturnsInsertAndError() {
        let (callback, _) = runMixedCollect(updateSkyflowID: "sid-missing") { request in
            let body: [String: Any] = ["error": ["message": "No Records Found"]]
            return (self.response(request, status: 404, headers: ["x-request-id": "RID"]), try! JSONSerialization.data(withJSONObject: body))
        }

        let records = callback.data["records"] as? [[String: Any]] ?? []
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual((records.first?["fields"] as? [String: String])?["skyflow_id"], "sid-new")
        let errors = callback.data["errors"] as? [[String: Any]] ?? []
        XCTAssertEqual(errors.count, 1)
        let error = errors.first?["error"] as? [String: Any]
        XCTAssertEqual(error?["code"] as? Int, 404)
        XCTAssertEqual(error?["message"] as? String, "No Records Found - request-id: RID")
    }
}

private extension URLSessionConfiguration {
    // After the exchange, this selector points at the original implementation.
    @objc class func mockedDefaultSessionConfiguration() -> URLSessionConfiguration {
        let configuration = mockedDefaultSessionConfiguration()
        configuration.protocolClasses = [MockURLProtocol.self] + (configuration.protocolClasses ?? [])
        return configuration
    }
}
