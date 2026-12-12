import Foundation

public struct JDTClassFileURI: Equatable, Hashable, Sendable {
    public let rawURI: String
    public let archiveName: String
    public let packageName: String
    public let className: String
    public let simpleTypeName: String
    public let archivePathHint: String?
    public let dependencyKey: String
    public let sourceEntryCandidates: [String]
    public let virtualDisplayPath: String

    public init(
        rawURI: String,
        archiveName: String,
        packageName: String,
        className: String,
        simpleTypeName: String,
        archivePathHint: String?,
        dependencyKey: String,
        sourceEntryCandidates: [String],
        virtualDisplayPath: String
    ) {
        self.rawURI = rawURI
        self.archiveName = archiveName
        self.packageName = packageName
        self.className = className
        self.simpleTypeName = simpleTypeName
        self.archivePathHint = archivePathHint
        self.dependencyKey = dependencyKey
        self.sourceEntryCandidates = sourceEntryCandidates
        self.virtualDisplayPath = virtualDisplayPath
    }
}

public enum JDTURIParser {
    public static func isJDTURI(_ uriString: String) -> Bool {
        uriString.lowercased().hasPrefix("jdt://")
    }

    public static func parse(_ uriString: String) -> JDTClassFileURI? {
        guard isJDTURI(uriString),
              let components = URLComponents(string: uriString),
              components.scheme?.lowercased() == "jdt"
        else {
            return nil
        }

        // Typical format: jdt://contents/<archive>/<package>/<ClassName.class>?=<project>/<escapedPath>=/...
        var pathParts = components.path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { String($0).removingPercentEncoding ?? String($0) }

        if components.host == "contents" {
            // Host is "contents", path starts directly at archive
        } else if let first = pathParts.first, first == "contents" {
            pathParts.removeFirst()
        }

        guard !pathParts.isEmpty else { return nil }

        let archiveName = pathParts[0]
        let className = pathParts.count >= 2 ? pathParts.last! : "\(archiveName).class"
        let middleParts = pathParts.count >= 3 ? Array(pathParts[1..<(pathParts.count - 1)]) : []
        let rawPackage = middleParts.joined(separator: ".")
        let packageName = (rawPackage == "(default package)") ? "" : rawPackage

        let baseNameWithoutExt: String
        if className.hasSuffix(".class") {
            baseNameWithoutExt = String(className.dropLast(".class".count))
        } else if className.hasSuffix(".java") {
            baseNameWithoutExt = String(className.dropLast(".java".count))
        } else {
            baseNameWithoutExt = className
        }

        let topLevelType = baseNameWithoutExt.split(separator: "$", maxSplits: 1).first.map(String.init) ?? baseNameWithoutExt
        let packagePath = packageName.isEmpty ? "" : packageName.replacingOccurrences(of: ".", with: "/") + "/"

        var candidates: [String] = []
        let primarySource = "\(packagePath)\(topLevelType).java"
        candidates.append(primarySource)
        if baseNameWithoutExt != topLevelType {
            candidates.append("\(packagePath)\(baseNameWithoutExt).java")
        }

        let archivePathHint = extractArchivePathHint(fromPercentEncodedQuery: components.percentEncodedQuery)
        let dependencyKey = archivePathHint ?? archiveName

        let displaySegments = [archiveName, packageName.isEmpty ? nil : packageName, className].compactMap { $0 }
        let virtualDisplayPath = displaySegments.joined(separator: " / ")

        return JDTClassFileURI(
            rawURI: uriString,
            archiveName: archiveName,
            packageName: packageName,
            className: className,
            simpleTypeName: baseNameWithoutExt,
            archivePathHint: archivePathHint,
            dependencyKey: dependencyKey,
            sourceEntryCandidates: candidates,
            virtualDisplayPath: virtualDisplayPath
        )
    }

    private static func extractArchivePathHint(fromPercentEncodedQuery query: String?) -> String? {
        guard let query, !query.isEmpty else { return nil }
        let decoded = query.removingPercentEncoding ?? query
        // JDT encodes classpath entries as:
        //   `=<projectName>/\/abs\/path\/to\/file.jar=/attr=/val=/`
        // or `=<projectName>/lib\/ext-lib.jar<com.example.ext(Greeter.class`
        let segments = decoded.components(separatedBy: "=/")
        for segment in segments {
            let withoutClassFrag = segment.split(separator: "<", maxSplits: 1).first.map(String.init) ?? segment
            let trimmed = withoutClassFrag.split(separator: "=", maxSplits: 1).first.map(String.init) ?? withoutClassFrag
            let pathPart: String
            var isAbsolute = false
            if let escapedStart = trimmed.range(of: "\\/") {
                let prefix = String(trimmed[..<escapedStart.lowerBound])
                if prefix.contains("/") {
                    // Relative path like `sample-project/lib\/ext-lib.jar`: keep after first `/`
                    if let firstSlash = prefix.firstIndex(of: "/") {
                        let relPrefix = String(prefix[prefix.index(after: firstSlash)...])
                        pathPart = relPrefix + String(trimmed[escapedStart.lowerBound...])
                    } else {
                        pathPart = String(trimmed[escapedStart.lowerBound...])
                        isAbsolute = true
                    }
                } else {
                    pathPart = String(trimmed[escapedStart.lowerBound...])
                    isAbsolute = true
                }
            } else {
                pathPart = trimmed
            }
            let cleaned = pathPart
                .replacingOccurrences(of: "\\/", with: "/")
                .replacingOccurrences(of: "\\", with: "/")
            let pathCandidate = cleaned.split(separator: "`", maxSplits: 1).first.map(String.init) ?? cleaned
            if pathCandidate.hasSuffix(".jar") || pathCandidate.hasSuffix(".jmod") || pathCandidate.contains("/Contents/Home") {
                if isAbsolute && !pathCandidate.hasPrefix("/") {
                    return "/" + pathCandidate
                }
                return pathCandidate
            }
        }
        return nil
    }
}
