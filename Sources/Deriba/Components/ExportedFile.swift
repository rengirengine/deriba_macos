import SwiftUI
import UniformTypeIdentifiers

/// The content of an export, which `savePanel` writes to a file.
struct ExportedFile: FileDocument {
    static let readableContentTypes: [UTType] = [.commaSeparatedText, .json, .svg, .png, .plainText]

    let contents: Data
    let contentType: UTType
    let fileName: String

    init(contents: Data, format: ExportFormat, fileName: String) {
        self.contents = contents
        self.fileName = fileName
        switch format {
        case .csv: contentType = .commaSeparatedText
        case .json: contentType = .json
        case .svg: contentType = .svg
        }
    }

    init(picture: Data, fileName: String) {
        contents = picture
        contentType = .png
        self.fileName = fileName
    }

    init(text: String, fileName: String) {
        contents = Data(text.utf8)
        contentType = .plainText
        self.fileName = fileName
    }

    init(configuration: ReadConfiguration) throws {
        contents = configuration.file.regularFileContents ?? Data()
        contentType = configuration.contentType
        fileName = configuration.file.filename ?? ""
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: contents)
    }
}

extension View {
    /// Shows the save panel while `export` has a value, and an alert while `problem` has a value. The panel
    /// sets `problem` if it cannot write the file. The caller sets it if the export command fails.
    func savePanel(for export: Binding<ExportedFile?>, problem: Binding<String?>, titleOfProblem: String) -> some View {
        fileExporter(
            isPresented: Binding(
                get: { export.wrappedValue != nil },
                set: { isPresented in if !isPresented { export.wrappedValue = nil } }
            ),
            document: export.wrappedValue,
            contentType: export.wrappedValue?.contentType ?? .data,
            defaultFilename: export.wrappedValue?.fileName ?? ""
        ) { result in
            if case .failure(let error) = result {
                problem.wrappedValue = error.localizedDescription
            }
        }
        .alert(
            titleOfProblem,
            isPresented: Binding(
                get: { problem.wrappedValue != nil },
                set: { isPresented in if !isPresented { problem.wrappedValue = nil } }
            ),
            presenting: problem.wrappedValue
        ) { _ in
            Button("OK") {}
        } message: { sentence in
            Text(SentenceText.attributed(SentenceText.complete(sentence)))
        }
    }
}
