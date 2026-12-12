import Foundation

public enum SupportedLanguageID: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case java = "java"
    case go = "go"
    case python = "python"
    case node = "node"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .java: return "Java"
        case .go: return "Go"
        case .python: return "Python"
        case .node: return "Node.js"
        }
    }

    public var serverDisplayName: String {
        switch self {
        case .java: return "JDT LS"
        case .go: return "gopls"
        case .python: return "Pyright"
        case .node: return "TypeScript LS"
        }
    }

    public var slowStartupHint: String {
        switch self {
        case .java:
            return "正在下载/加载 Maven/Gradle 依赖（可检查 Maven settings.xml）"
        case .go:
            return "正在下载/加载 Go 依赖（可检查 GOPROXY / GOMODCACHE）"
        case .python:
            return "正在扫描 Python 依赖与索引，耗时较长请稍候"
        case .node:
            return "正在加载 TypeScript/JS 项目索引，耗时较长请稍候"
        }
    }
}

public enum LanguageDetector {
    public static func monacoLanguage(for fileURL: URL) -> String {
        let fileName = fileURL.lastPathComponent.lowercased()
        let ext = fileURL.pathExtension.lowercased()

        switch fileName {
        case "pom.xml":
            return "xml"
        case "build.gradle", "settings.gradle":
            return "groovy"
        case "build.gradle.kts", "settings.gradle.kts":
            return "kotlin"
        case "dockerfile":
            return "dockerfile"
        case "makefile":
            return "shell"
        case "go.mod", "go.sum", "go.work", "pyproject.toml", "pipfile", "requirements.txt":
            return "ini"
        default:
            break
        }

        switch ext {
        case "java":
            return "java"
        case "go":
            return "go"
        case "py", "pyi", "pyw":
            return "python"
        case "js", "mjs", "cjs", "jsx":
            return "javascript"
        case "ts", "tsx", "mts", "cts":
            return "typescript"
        case "kt", "kts":
            return "kotlin"
        case "groovy", "gradle":
            return "groovy"
        case "scala":
            return "scala"
        case "xml", "xsd", "xsl", "xslt", "fxml", "plist", "svg":
            return "xml"
        case "json", "jsonl":
            return "json"
        case "yml", "yaml":
            return "yaml"
        case "md", "markdown":
            return "markdown"
        case "properties", "ini", "cfg", "conf", "toml", "env":
            return "ini"
        case "sql":
            return "sql"
        case "sh", "bash", "zsh":
            return "shell"
        case "html", "htm":
            return "html"
        case "css", "scss", "less":
            return ext
        case "swift":
            return "swift"
        case "c", "h":
            return "c"
        case "cc", "cpp", "cxx", "hpp":
            return "cpp"
        default:
            return "plaintext"
        }
    }

    public static func lspLanguageID(for fileURL: URL) -> String {
        let ext = fileURL.pathExtension.lowercased()
        switch ext {
        case "java":
            return "java"
        case "go":
            return "go"
        case "py", "pyi", "pyw":
            return "python"
        case "tsx":
            return "typescriptreact"
        case "jsx":
            return "javascriptreact"
        case "ts", "mts", "cts":
            return "typescript"
        case "js", "mjs", "cjs":
            return "javascript"
        default:
            return monacoLanguage(for: fileURL)
        }
    }

    public static func languageServerKind(for fileURL: URL) -> SupportedLanguageID? {
        let ext = fileURL.pathExtension.lowercased()
        switch ext {
        case "java":
            return .java
        case "go":
            return .go
        case "py", "pyi", "pyw":
            return .python
        case "js", "jsx", "mjs", "cjs", "ts", "tsx", "mts", "cts":
            return .node
        default:
            return nil
        }
    }

    public static func languageServerKind(forMonacoLanguage language: String, uri: String) -> SupportedLanguageID? {
        if JDTURIParser.isJDTURI(uri) {
            return .java
        }
        if let url = URL(string: uri), url.isFileURL, let byExt = languageServerKind(for: url) {
            return byExt
        }
        switch language {
        case "java":
            return .java
        case "go":
            return .go
        case "python":
            return .python
        case "javascript", "javascriptreact", "typescript", "typescriptreact":
            return .node
        default:
            return nil
        }
    }
}
