import Foundation
import XCTest
@testable import CodeViewerCore

final class JavaProjectDetectorTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodeViewerProjectTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    func testDetectsMavenProject() throws {
        FileManager.default.createFile(atPath: tempRoot.appendingPathComponent("pom.xml").path, contents: Data())

        let info = try JavaProjectDetector().detect(at: tempRoot)
        XCTAssertEqual(info.buildSystem, .maven)
        XCTAssertTrue(info.hasMaven)
        XCTAssertFalse(info.hasGradle)
        XCTAssertEqual(info.detectedMarkers, [.pomXML])
        XCTAssertEqual(info.buildSystem.displayTitle, "Maven")
    }

    func testDetectsGradleProjectWithBuildAndSettingsGradle() throws {
        FileManager.default.createFile(atPath: tempRoot.appendingPathComponent("build.gradle").path, contents: Data())
        FileManager.default.createFile(atPath: tempRoot.appendingPathComponent("settings.gradle").path, contents: Data())

        let info = try JavaProjectDetector().detect(at: tempRoot)
        XCTAssertEqual(info.buildSystem, .gradle)
        XCTAssertFalse(info.hasMaven)
        XCTAssertTrue(info.hasGradle)
        XCTAssertEqual(info.detectedMarkers, [.buildGradle, .settingsGradle])
    }

    func testDetectsKotlinDslGradleProject() throws {
        FileManager.default.createFile(atPath: tempRoot.appendingPathComponent("settings.gradle.kts").path, contents: Data())

        let info = try JavaProjectDetector().detect(at: tempRoot)
        XCTAssertEqual(info.buildSystem, .gradle)
        XCTAssertEqual(info.detectedMarkers, [.settingsGradleKts])
    }

    func testDetectsMixedMavenAndGradleProject() throws {
        FileManager.default.createFile(atPath: tempRoot.appendingPathComponent("pom.xml").path, contents: Data())
        FileManager.default.createFile(atPath: tempRoot.appendingPathComponent("build.gradle.kts").path, contents: Data())

        let info = try JavaProjectDetector().detect(at: tempRoot)
        XCTAssertEqual(info.buildSystem, .mavenAndGradle)
        XCTAssertTrue(info.hasMaven)
        XCTAssertTrue(info.hasGradle)
    }

    func testDetectsPlainFolderWhenNoMarkersPresent() throws {
        let info = try JavaProjectDetector().detect(at: tempRoot)
        XCTAssertEqual(info.buildSystem, .plainFolder)
        XCTAssertTrue(info.detectedMarkers.isEmpty)
    }

    func testThrowsForMissingDirectoryAndFilePath() throws {
        let missing = tempRoot.appendingPathComponent("does-not-exist", isDirectory: true)
        XCTAssertThrowsError(try JavaProjectDetector().detect(at: missing)) { error in
            XCTAssertEqual(error as? JavaProjectError, .directoryNotFound(missing.standardizedFileURL.path))
        }

        let fileURL = tempRoot.appendingPathComponent("App.java")
        FileManager.default.createFile(atPath: fileURL.path, contents: Data("class App {}".utf8))
        XCTAssertThrowsError(try JavaProjectDetector().detect(at: fileURL)) { error in
            XCTAssertEqual(error as? JavaProjectError, .notADirectory(fileURL.standardizedFileURL.path))
        }
    }
}
