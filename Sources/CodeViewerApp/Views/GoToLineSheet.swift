import SwiftUI

public struct GoToLineSheet: View {
    @Binding var isPresented: Bool
    let currentLine: Int
    let onJump: (Int, Int) -> Void

    @State private var inputText: String = ""

    public init(
        isPresented: Binding<Bool>,
        currentLine: Int,
        onJump: @escaping (Int, Int) -> Void
    ) {
        self._isPresented = isPresented
        self.currentLine = currentLine
        self.onJump = onJump
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Go to Line/Column")
                .font(.headline)

            Text("Enter line or line:column (e.g. 42 or 42:12)")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField("Line[:Column]", text: $inputText)
                .textFieldStyle(.roundedBorder)
                .onSubmit(submit)

            HStack {
                Spacer()
                Button("Cancel") {
                    isPresented = false
                }
                .keyboardShortcut(.cancelAction)

                Button("Jump") {
                    submit()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .frame(width: 300)
        .onAppear {
            inputText = "\(currentLine)"
        }
    }

    private func submit() {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":", maxSplits: 1).map(String.init)
        guard let line = Int(parts.first ?? ""), line > 0 else {
            return
        }
        let column = parts.count > 1 ? max(1, Int(parts[1]) ?? 1) : 1
        onJump(line, column)
        isPresented = false
    }
}
