import Foundation
import XCTest
@testable import CodeViewerCore

final class JDTIntegrationLiveTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodeViewerLiveJDT-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    func testRealJDTLSDefinitionAndDependencyClassFileContents() async throws {
        let locator = JDTLSRuntimeLocator()
        let runtime: JDTLSRuntimeConfiguration
        do {
            runtime = try locator.locate()
        } catch {
            throw XCTSkip("Skipping live JDT LS test: \(error.localizedDescription)")
        }

        // 1. Build an external dependency JAR (class-only) + separate -sources.jar
        let extSrcDir = tempRoot.appendingPathComponent("ext-src", isDirectory: true)
        let extClassesDir = tempRoot.appendingPathComponent("ext-classes", isDirectory: true)
        let extPkgDir = extSrcDir.appendingPathComponent("com/example/ext", isDirectory: true)
        try FileManager.default.createDirectory(at: extPkgDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: extClassesDir, withIntermediateDirectories: true)

        let greeterSource = """
        package com.example.ext;

        public class Greeter {
            public static String hello(String target) {
                return "Hello, " + target;
            }
        }
        """
        let greeterJavaURL = extPkgDir.appendingPathComponent("Greeter.java")
        try greeterSource.write(to: greeterJavaURL, atomically: true, encoding: .utf8)

        let jdkBinDir = runtime.javaExecutableURL.deletingLastPathComponent()
        let javacURL = jdkBinDir.appendingPathComponent("javac")
        let jarURL = jdkBinDir.appendingPathComponent("jar")

        try runTool(javacURL, args: ["-d", extClassesDir.path, greeterJavaURL.path])

        let projectDir = tempRoot.appendingPathComponent("sample-project", isDirectory: true)
        let libDir = projectDir.appendingPathComponent("lib", isDirectory: true)
        let srcPkgDir = projectDir.appendingPathComponent("src/com/example/app", isDirectory: true)
        try FileManager.default.createDirectory(at: libDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: srcPkgDir, withIntermediateDirectories: true)

        let extJarURL = libDir.appendingPathComponent("ext-lib.jar")
        try runTool(jarURL, args: ["cf", extJarURL.path, "-C", extClassesDir.path, "."])

        let extSourcesJarURL = tempRoot.appendingPathComponent("ext-lib-sources.jar")
        try runTool(jarURL, args: ["cf", extSourcesJarURL.path, "-C", extSrcDir.path, "."])

        // 2. Create a minimal Java project with .project and .classpath referencing src + lib/ext-lib.jar
        let dotProject = """
        <?xml version="1.0" encoding="UTF-8"?>
        <projectDescription>
            <name>sample-project</name>
            <natures>
                <nature>org.eclipse.jdt.core.javanature</nature>
            </natures>
        </projectDescription>
        """
        try dotProject.write(to: projectDir.appendingPathComponent(".project"), atomically: true, encoding: .utf8)

        let dotClasspath = """
        <?xml version="1.0" encoding="UTF-8"?>
        <classpath>
            <classpathentry kind="src" path="src"/>
            <classpathentry kind="con" path="org.eclipse.jdt.launching.JRE_CONTAINER"/>
            <classpathentry kind="lib" path="lib/ext-lib.jar"/>
            <classpathentry kind="output" path="bin"/>
        </classpath>
        """
        try dotClasspath.write(to: projectDir.appendingPathComponent(".classpath"), atomically: true, encoding: .utf8)

        let serviceSource = """
        package com.example.app;

        public class LocalService {
            public String compute() {
                return "ok";
            }
        }
        """
        let serviceURL = srcPkgDir.appendingPathComponent("LocalService.java")
        try serviceSource.write(to: serviceURL, atomically: true, encoding: .utf8)

        let appSource = """
        package com.example.app;

        import java.util.List;
        import com.example.ext.Greeter;

        public class App {
            public void run() {
                LocalService svc = new LocalService();
                String a = svc.compute();
                String b = Greeter.hello(a);
                List<String> items = List.of(b);
                System.out.println(items.size());
            }
        }
        """
        let appURL = srcPkgDir.appendingPathComponent("App.java")
        try appSource.write(to: appURL, atomically: true, encoding: .utf8)

        let paymentSource = """
        package com.example.app;

        public interface Payment {
            void pay(int amount);
        }
        """
        let paymentURL = srcPkgDir.appendingPathComponent("Payment.java")
        try paymentSource.write(to: paymentURL, atomically: true, encoding: .utf8)

        let cardPaymentSource = """
        package com.example.app;

        public class CardPayment implements Payment {
            @Override
            public void pay(int amount) {
                System.out.println("card:" + amount);
            }
        }
        """
        let cardPaymentURL = srcPkgDir.appendingPathComponent("CardPayment.java")
        try cardPaymentSource.write(to: cardPaymentURL, atomically: true, encoding: .utf8)

        let cashPaymentSource = """
        package com.example.app;

        public class CashPayment implements Payment {
            @Override
            public void pay(int amount) {
                System.out.println("cash:" + amount);
            }
        }
        """
        let cashPaymentURL = srcPkgDir.appendingPathComponent("CashPayment.java")
        try cashPaymentSource.write(to: cashPaymentURL, atomically: true, encoding: .utf8)

        let checkoutSource = """
        package com.example.app;

        import java.util.function.IntConsumer;

        public class Checkout {
            public void runCheckout(Payment payment) {
                payment.pay(100);
                IntConsumer fn = payment::pay;
                fn.accept(200);
            }
        }
        """
        let checkoutURL = srcPkgDir.appendingPathComponent("Checkout.java")
        try checkoutSource.write(to: checkoutURL, atomically: true, encoding: .utf8)

        // 3. Start JDTLSService with an isolated temp cache
        let cache = JDTLSWorkspaceCache(baseDirectory: tempRoot.appendingPathComponent("jdt-cache", isDirectory: true))
        let statusBox = StatusRecorder()
        let service = JDTLSService(
            workspaceCache: cache,
            runtimeLocator: locator,
            onStatusChange: { status in
                statusBox.record(status)
            }
        )

        await service.start(projectRootURL: projectDir)

        // Wait up to 30s for JDT LS Ready status
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline {
            if statusBox.isReady { break }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTAssertTrue(statusBox.isReady, "JDT LS did not reach ready state. Status history: \(statusBox.history)")

        let appURI = appURL.standardizedFileURL.absoluteString
        await service.didOpenDocument(uri: appURI, languageID: "java", text: appSource)

        // 4. Local file definition: `compute()` on line 9, col 25 -> LocalService.java line 4
        let localLocations = try await service.definition(uri: appURI, line: 9, column: 25)
        XCTAssertFalse(localLocations.isEmpty, "Expected local definition for svc.compute()")
        XCTAssertEqual(
            URL(string: localLocations[0].uri)?.standardizedFileURL.path,
            serviceURL.standardizedFileURL.path
        )
        XCTAssertEqual(localLocations[0].range.start.oneBasedLine, 4)

        // 5. JDK dependency definition: `List` on line 11, col 10 -> jdt:// java.util.List
        let jdkLocations = try await service.definition(uri: appURI, line: 11, column: 10)
        XCTAssertFalse(jdkLocations.isEmpty, "Expected JDK jdt:// definition for List")
        let jdkURI = jdkLocations[0].uri
        XCTAssertTrue(JDTURIParser.isJDTURI(jdkURI), "Expected jdt:// URI, got: \(jdkURI)")
        let jdkContents = try await service.classFileContents(uri: jdkURI)
        XCTAssertNotNil(jdkContents)
        XCTAssertTrue(jdkContents?.contains("interface List") == true)

        // 6. External JAR without sources: `hello` on line 10, col 29 -> jdt:// ext-lib.jar Greeter
        let extLocations = try await service.definition(uri: appURI, line: 10, column: 29)
        XCTAssertFalse(extLocations.isEmpty, "Expected jdt:// definition for Greeter.hello")
        let extURI = extLocations[0].uri
        XCTAssertTrue(JDTURIParser.isJDTURI(extURI), "Expected jdt:// URI, got: \(extURI)")

        let extContents = try await service.classFileContents(uri: extURI)
        XCTAssertNotNil(extContents)
        let extText = try XCTUnwrap(extContents)
        print("LIVE_JDT_EXT_URI:", extURI)
        print("LIVE_JDT_EXT_CONTENTS_HEADER:", String(extText.prefix(240)))
        XCTAssertTrue(extText.contains("Greeter"))
        XCTAssertTrue(DecompiledContentDetector.isDecompiled(extText), "Expected decompiled marker in: \(extText.prefix(240))")

        // Verify Attach Sources extraction for that exact jdt:// URI
        let parsedExt = try XCTUnwrap(JDTURIParser.parse(extURI))
        let attachedSource = try SourcesJarReader.extractSource(from: extSourcesJarURL, for: parsedExt)
        XCTAssertEqual(attachedSource, greeterSource)

        // 7. Navigate from inside the jdt:// dependency document (`String` on Greeter)
        await service.didOpenDocument(uri: extURI, languageID: "java", text: extText)
        if let lineIdx = extText.components(separatedBy: .newlines).firstIndex(where: { $0.contains("String") }),
           let colRange = extText.components(separatedBy: .newlines)[lineIdx].range(of: "String") {
            let lineNum = lineIdx + 1
            let colNum = extText.components(separatedBy: .newlines)[lineIdx].distance(
                from: extText.components(separatedBy: .newlines)[lineIdx].startIndex,
                to: colRange.lowerBound
            ) + 1
            let nestedDefs = try await service.definition(uri: extURI, line: lineNum, column: colNum)
            XCTAssertFalse(nestedDefs.isEmpty, "Expected nested definition inside jdt:// dependency tab")
            XCTAssertTrue(JDTURIParser.isJDTURI(nestedDefs[0].uri))
        }

        // 8. Phase 3a Forward: Payment.pay -> implementations (CardPayment & CashPayment)
        let paymentURI = paymentURL.standardizedFileURL.absoluteString
        let cardURI = cardPaymentURL.standardizedFileURL.absoluteString
        let cashURI = cashPaymentURL.standardizedFileURL.absoluteString
        let checkoutURI = checkoutURL.standardizedFileURL.absoluteString
        await service.didOpenDocument(uri: paymentURI, languageID: "java", text: paymentSource)
        await service.didOpenDocument(uri: cardURI, languageID: "java", text: cardPaymentSource)
        await service.didOpenDocument(uri: cashURI, languageID: "java", text: cashPaymentSource)
        await service.didOpenDocument(uri: checkoutURI, languageID: "java", text: checkoutSource)

        let implLocations = try await service.implementations(uri: paymentURI, line: 4, column: 11)
        let implPaths = Set(implLocations.compactMap { URL(string: $0.uri)?.lastPathComponent })
        print("LIVE_JDT_IMPLEMENTATIONS:", implPaths)
        XCTAssertTrue(implPaths.contains("CardPayment.java"), "Expected CardPayment.java in \(implPaths)")
        XCTAssertTrue(implPaths.contains("CashPayment.java"), "Expected CashPayment.java in \(implPaths)")

        // 9. Phase 3a Reverse: CardPayment.pay -> super interface Payment.pay via TypeHierarchy + supertypes
        let superTargets = try await service.superTargets(uri: cardURI, line: 5, column: 18)
        print("LIVE_JDT_SUPERTARGETS:", superTargets)
        XCTAssertFalse(superTargets.isEmpty, "Expected Payment.pay super target")
        XCTAssertEqual(URL(string: superTargets[0].location.uri)?.lastPathComponent, "Payment.java")
        XCTAssertEqual(superTargets[0].location.range.start.oneBasedLine, 4)

        // 10. Phase 3b Callers / References: Payment.pay -> Checkout call site & :: method ref (excluding declaration)
        let refs = try await service.references(uri: paymentURI, line: 4, column: 11, includeDeclaration: false)
        print("LIVE_JDT_REFERENCES_COUNT:", refs.count)
        let checkoutRefs = refs.filter { URL(string: $0.uri)?.lastPathComponent == "Checkout.java" }
        XCTAssertEqual(checkoutRefs.count, 2, "Expected both call site and method ref in Checkout.java: \(refs)")
        let checkoutLines = checkoutSource.components(separatedBy: .newlines)
        let classifiedKinds = checkoutRefs.map { ref in
            let lineIdx = ref.range.start.oneBasedLine - 1
            let text = (lineIdx >= 0 && lineIdx < checkoutLines.count) ? checkoutLines[lineIdx] : ""
            return ReferenceUsageClassifier.classify(lineText: text, oneBasedColumn: ref.range.start.oneBasedColumn)
        }
        XCTAssertEqual(Set(classifiedKinds), [.methodCall, .methodReference])

        await service.shutdown()
    }

    func testMavenPomProjectEarlyDidOpenAndChainedBuilderNavigation() async throws {
        let locator = JDTLSRuntimeLocator()
        do {
            _ = try locator.locate()
        } catch {
            throw XCTSkip("Skipping live JDT LS Maven test: \(error.localizedDescription)")
        }

        let mavenProjectDir = tempRoot.appendingPathComponent("maven-builder-demo", isDirectory: true)
        let pkgDir = mavenProjectDir.appendingPathComponent("src/main/java/com/demo/agent", isDirectory: true)
        try FileManager.default.createDirectory(at: pkgDir, withIntermediateDirectories: true)

        let pomXML = """
        <project xmlns="http://maven.apache.org/POM/4.0.0"
                 xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
                 xsi:schemaLocation="http://maven.apache.org/POM/4.0.0 http://maven.apache.org/xsd/maven-4.0.0.xsd">
            <modelVersion>4.0.0</modelVersion>
            <groupId>com.demo</groupId>
            <artifactId>maven-builder-demo</artifactId>
            <version>1.0.0</version>
            <properties>
                <maven.compiler.source>17</maven.compiler.source>
                <maven.compiler.target>17</maven.compiler.target>
            </properties>
        </project>
        """
        try pomXML.write(to: mavenProjectDir.appendingPathComponent("pom.xml"), atomically: true, encoding: .utf8)

        let configSource = """
        package com.demo.agent;

        public class ReactAgentConfig {
            private String apiKey;
            private String model;

            public ReactAgentConfig() {
            }

            public ReactAgentConfig withApiKey(String apiKey) {
                this.apiKey = apiKey;
                return this;
            }

            public ReactAgentConfig withModel(String model) {
                this.model = model;
                return this;
            }
        }
        """
        let configURL = pkgDir.appendingPathComponent("ReactAgentConfig.java")
        try configSource.write(to: configURL, atomically: true, encoding: .utf8)

        let bootstrapSource = """
        package com.demo.agent;

        public class AgentBootstrap {
            public ReactAgentConfig create() {
                return new ReactAgentConfig()
                    .withApiKey("sk-test")
                    .withModel("gpt-5");
            }
        }
        """
        let bootstrapURL = pkgDir.appendingPathComponent("AgentBootstrap.java")
        try bootstrapSource.write(to: bootstrapURL, atomically: true, encoding: .utf8)

        let cache = JDTLSWorkspaceCache(baseDirectory: tempRoot.appendingPathComponent("maven-cache", isDirectory: true))
        let statusBox = StatusRecorder()
        let service = JDTLSService(
            workspaceCache: cache,
            runtimeLocator: locator,
            onStatusChange: { status in
                statusBox.record(status)
            }
        )

        let configURI = configURL.standardizedFileURL.absoluteString
        let bootstrapURI = bootstrapURL.standardizedFileURL.absoluteString

        // Simulate user clicking files in the tree BEFORE JDT LS finishes starting/importing Maven
        await service.didOpenDocument(uri: configURI, languageID: "java", text: configSource)
        await service.didOpenDocument(uri: bootstrapURI, languageID: "java", text: bootstrapSource)
        let pendingBeforeStart = await service.pendingOpenCount()
        XCTAssertEqual(pendingBeforeStart, 2)

        await service.start(projectRootURL: mavenProjectDir)

        let deadline = Date().addingTimeInterval(45)
        while Date() < deadline {
            if statusBox.isReady { break }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTAssertTrue(statusBox.isReady, "Maven JDT LS did not reach ready state: \(statusBox.history)")
        try await Task.sleep(for: .milliseconds(300))

        // 1. Chained builder call `.withApiKey("sk-test")` on AgentBootstrap.java line 6 col 15 -> ReactAgentConfig.java line 10
        let defLocations = try await service.definition(uri: bootstrapURI, line: 6, column: 15)
        let firstDef = try XCTUnwrap(defLocations.first, "Expected definition for chained .withApiKey(...)")
        XCTAssertEqual(URL(string: firstDef.uri)?.lastPathComponent, "ReactAgentConfig.java")
        XCTAssertEqual(firstDef.range.start.oneBasedLine, 10)

        // 2. Clicking on `withApiKey` declaration itself (line 10, col 30) -> either self or empty,
        //    and declaration identifier + references still resolve callers in AgentBootstrap.java!
        let declCheck = await service.isCursorOnDeclarationIdentifier(uri: configURI, line: 10, column: 30)
        XCTAssertTrue(declCheck, "Expected isCursorOnDeclarationIdentifier true on withApiKey declaration")

        let builderRefs = try await service.references(uri: configURI, line: 10, column: 30, includeDeclaration: false)
        print("LIVE_MAVEN_WITHAPIKEY_REFS:", builderRefs)
        let firstRef = try XCTUnwrap(builderRefs.first, "Expected AgentBootstrap.java caller for withApiKey")
        XCTAssertEqual(URL(string: firstRef.uri)?.lastPathComponent, "AgentBootstrap.java")
        XCTAssertEqual(firstRef.range.start.oneBasedLine, 6)

        await service.shutdown()
    }

    private func runTool(_ executable: URL, args: [String]) throws {
        let proc = Process()
        proc.executableURL = executable
        proc.arguments = args
        let errPipe = Pipe()
        proc.standardError = errPipe
        try proc.run()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            let err = String(decoding: errPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            XCTFail("\(executable.lastPathComponent) failed: \(err)")
        }
    }
}

private final class StatusRecorder: @unchecked Sendable {
    private let lock = NSLock()
    var history: [JDTLSServiceStatus] = []
    var isReady: Bool {
        lock.withLock {
            history.contains(where: \.isReady)
        }
    }

    func record(_ status: JDTLSServiceStatus) {
        lock.withLock {
            history.append(status)
        }
    }
}
