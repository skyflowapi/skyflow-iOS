//
//  RevealSkyflowLabelViewTests.swift
//  
//
//  Created by Bharti Sagar on 19/04/23.
//

import Foundation
import XCTest

@testable import SkyflowFlowVault
@testable import SkyflowCore

class RevealSkyflowLabelViewTests: XCTestCase {
    
    func testSkyflowLabelViewUpdateValMethod(){
        let label = Label(input: RevealElementInput(token: "token", label: "label").data, options: RevealElementOptions().data)
        label.updateVal(value: "123")
        XCTAssertEqual(label.getValue(), "123")
        XCTAssertEqual(label.actualValue, "123")
    }
    func testSkyflowLabelViewUpdateValMethodWithEmptyFormatTranslation(){
        let label = Label(input: RevealElementInput(token: "token", label: "label").data, options: RevealElementOptions(format: "").data)
        label.updateVal(value: "123")
        XCTAssertEqual(label.actualValue, "123")
    }

    func testSkyflowLabelViewUpdateValMethodWithFormatEmptyTranslation(){
        let config = Configuration(vaultID: "vault id", vaultURL:"vault url", tokenProvider: DemoTokenProvider(), options: Options(env: Env.DEV))

        // Initialize skyflow client
        let skyflowClient = SkyflowFlowVault.initialize(config)

        // Create a Reveal Container
        let container = skyflowClient.container(type: ContainerType.REVEAL)
        // Create Reveal Elements
        let cardNumberInput = RevealElementInput(
            token: "<TOKEN_1>",
            label: "cardnumber",
            altText: "XXXX XXXX XXXX XXXX"
        )

        let cardNumberElement = container?.create(input: cardNumberInput, options: RevealElementOptions(format: "X-X-X-X-X"))
        cardNumberElement?.updateVal(value: "12345")
        XCTAssertEqual(cardNumberElement?.skyflowLabelView.label.secureText, "1-2-3-4-5")
        XCTAssertEqual(cardNumberElement?.actualValue, "12345")
        XCTAssertEqual(cardNumberElement?.getValue(), "12345")
    }
    func testSkyflowLabelViewFormatInputMethodWithEmptyFormatTranslation(){
        let label = Label(input: RevealElementInput(token: "token", label: "label").data, options: RevealElementOptions().data)
        let result = label.formatInput(input: "1234", format: "X-X-X-X", translation: ["X": "[0-9]"])
        XCTAssertEqual(result, "1-2-3-4")
    }
    func testSkyflowLabelViewFormatInputMethodCase2(){
        let label = Label(input: RevealElementInput(token: "token", label: "label").data, options: RevealElementOptions().data)
        let result = label.formatInput(input: "", format: "X-X-X-X", translation: ["X": "[0-9]"])
        XCTAssertEqual(result, "")
    }
    func testSkyflowLabelViewFormatInputMethodCase3(){ // when reveal data is less than format length
        let label = Label(input: RevealElementInput(token: "token", label: "label").data, options: RevealElementOptions().data)
        let result = label.formatInput(input: "123", format: "X-X-X-X", translation: ["X": "[0-9]"])
        XCTAssertEqual(result, "1-2-3")
    }
    func testSkyflowLabelViewFormatInputMethodCase4(){ // when reveal data is greater than format length
        let label = Label(input: RevealElementInput(token: "token", label: "label").data, options: RevealElementOptions().data)
        let result = label.formatInput(input: "12345", format: "X-X-X-X", translation: ["X": "[0-9]"])
        XCTAssertEqual(result, "1-2-3-4")
    }
    func testSkyflowLabelViewFormatInputMethodCase5(){ // when translation doesnt contain format character
        let label = Label(input: RevealElementInput(token: "token", label: "label").data, options: RevealElementOptions().data)
        let result = label.formatInput(input: "12345", format: "X-X-X-X", translation: ["Y": "[0-9]"])
        XCTAssertEqual(result, "X-X-X-X")
    }
    func testSkyflowLabelViewFormatInputMethodCase6(){ // when translation doesnt contain format character
        let label = Label(input: RevealElementInput(token: "token", label: "label").data, options: RevealElementOptions().data)
        let result = label.formatInput(input: "12345", format: "", translation: ["X": "[0-9]"])
        XCTAssertEqual(result, "")
    }
    func testSkyflowLabelViewFormatInputMethodCase7(){ // when reveal data is not same as regex in translation
        let label = Label(input: RevealElementInput(token: "token", label: "label").data, options: RevealElementOptions().data)
        let result = label.formatInput(input: "12345", format: "XXXX", translation: ["X": "[A-Z]"])
        XCTAssertEqual(result, "")
    }
    func testSkyflowLabelViewFormatInputMethodCase8(){ // when reveal data is not same as regex in translation
        let label = Label(input: RevealElementInput(token: "token", label: "label").data, options: RevealElementOptions().data)
        let result = label.formatInput(input: "ZA", format: "XXXX", translation: ["X": "[ZA]"])
        XCTAssertEqual(result, "ZA")
    }
    func testSkyflowLabelViewFormatInputMethodCase9(){ // when reveal data type is not same as regex in translation
        let label = Label(input: RevealElementInput(token: "token", label: "label").data, options: RevealElementOptions().data)
        let result = label.formatInput(input: "ZA", format: "XXXX", translation: ["X": "[-]"])
        XCTAssertEqual(result, "")
    }
    
    func testCopyEnabled() {
        let label = SkyflowLabelView( input: RevealElementInput(token: "token", label: "label").data, options: RevealElementOptions(enableCopy: true).data)
        label.updateVal(value: "demo", actualValue: "demo")
        XCTAssertTrue(label.label.copyAfterReveal)
        }

    func testCopyDisabled() {
        let label = SkyflowLabelView( input: RevealElementInput(token: "token", label: "label").data, options: RevealElementOptions(enableCopy: false).data)
        label.updateVal(value: "demo", actualValue: nil)
        XCTAssertTrue(label.label.copyAfterReveal == false)
        }

    func testLongPressCopyUnavailableWhenCopyDisabled() {
        for options in [RevealElementOptions(), RevealElementOptions(enableCopy: false), RevealElementOptions(enableCopy: nil)] {
            let label = Label(input: RevealElementInput(token: "token", label: "label").data, options: options.data)
            label.updateVal(value: "secret")
            let inner = label.skyflowLabelView.label

            XCTAssertFalse(inner.isCopyingEnabled)
            XCTAssertNil(inner.longPressGestureRecognizer)
            XCTAssertFalse(inner.canBecomeFirstResponder)
            XCTAssertFalse(inner.canPerformAction(#selector(UIResponderStandardEditActions.copy(_:)), withSender: nil))
        }
    }

    func testLongPressCopyAvailableWhenCopyEnabled() {
        let label = Label(input: RevealElementInput(token: "token", label: "label").data, options: RevealElementOptions(enableCopy: true).data)
        label.updateVal(value: "secret")
        let inner = label.skyflowLabelView.label

        XCTAssertNotNil(inner.longPressGestureRecognizer)
        XCTAssertNotNil(inner.copyIconImageView)
        XCTAssertTrue(inner.canPerformAction(#selector(UIResponderStandardEditActions.copy(_:)), withSender: nil))
    }

//    func testCopyIconTapped() {
//        let label = SkyflowLabelView( input: RevealElementInput(token: "token", label: "label").data, options: RevealElementOptions(enableCopy: true).data)
//        label.label.text = "Hello, World!"
//        label.updateVal(value: "demo", actualValue: "value")
//        XCTAssertTrue(label.label.copyAfterReveal)
//        label.label.copyAfterReveal = true
//        XCTAssertTrue(label.label.actualValue == "value")
//
//        label.label.copyIconTapped(UITapGestureRecognizer())
//
//        XCTAssertEqual(UIPasteboard.general.string, "Hello, World!")
//    }
}
