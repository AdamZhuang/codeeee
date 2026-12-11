import Foundation
import XCTest
@testable import CodeViewerCore

final class LanguageAndShortcutTests: XCTestCase {
    func testLanguageDetectionForJavaAndBuildFiles() {
        XCTAssertEqual(LanguageDetector.monacoLanguage(for: URL(fileURLWithPath: "/src/App.java")), "java")
        XCTAssertEqual(LanguageDetector.monacoLanguage(for: URL(fileURLWithPath: "/pom.xml")), "xml")
        XCTAssertEqual(LanguageDetector.monacoLanguage(for: URL(fileURLWithPath: "/build.gradle")), "groovy")
        XCTAssertEqual(LanguageDetector.monacoLanguage(for: URL(fileURLWithPath: "/settings.gradle.kts")), "kotlin")
        XCTAssertEqual(LanguageDetector.monacoLanguage(for: URL(fileURLWithPath: "/application.yml")), "yaml")
        XCTAssertEqual(LanguageDetector.monacoLanguage(for: URL(fileURLWithPath: "/application.properties")), "ini")
    }

    func testIntelliJMacOSShortcutsMatchSpec() {
        XCTAssertEqual(IDEAShortcut.navigateBack.displayKeyCombo, "⌘[")
        XCTAssertEqual(IDEAShortcut.navigateForward.displayKeyCombo, "⌘]")
        XCTAssertEqual(IDEAShortcut.findInFile.displayKeyCombo, "⌘F")
        XCTAssertEqual(IDEAShortcut.globalSearch.displayKeyCombo, "⌘⇧F")
        XCTAssertEqual(IDEAShortcut.goToDeclaration.displayKeyCombo, "⌘B")
        XCTAssertEqual(IDEAShortcut.goToImplementation.displayKeyCombo, "⌥⌘B")
        XCTAssertEqual(IDEAShortcut.goToSuperMethod.displayKeyCombo, "⌘U")
        XCTAssertEqual(IDEAShortcut.findUsages.displayKeyCombo, "⌥⌘F7")
        XCTAssertEqual(IDEAShortcut.searchFiles.displayKeyCombo, "⌘⇧O")
        XCTAssertEqual(IDEAShortcut.searchSymbols.displayKeyCombo, "⌥⌘O")
        XCTAssertTrue(IDEAShortcut.globalSearch.isImplemented)
    }

    func testDocumentFileReaderRejectsBinaryAndReadsUTF8() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodeViewerReadTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let javaURL = tempDir.appendingPathComponent("Hello.java")
        try "public class Hello {}".write(to: javaURL, atomically: true, encoding: .utf8)
        XCTAssertEqual(try DocumentFileReader.readText(at: javaURL), "public class Hello {}")

        let binaryURL = tempDir.appendingPathComponent("Hello.class")
        try Data([0xCA, 0xFE, 0xBA, 0xBE, 0x00, 0x00, 0x00, 0x41]).write(to: binaryURL)
        XCTAssertThrowsError(try DocumentFileReader.readText(at: binaryURL)) { error in
            XCTAssertEqual(error as? DocumentReadError, .binaryFileNotSupported("Hello.class"))
        }
    }
}
