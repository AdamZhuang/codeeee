import Foundation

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
        default:
            break
        }

        switch ext {
        case "java":
            return "java"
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
        case "js", "mjs", "cjs", "jsx":
            return "javascript"
        case "ts", "tsx":
            return "typescript"
        case "py":
            return "python"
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
}
