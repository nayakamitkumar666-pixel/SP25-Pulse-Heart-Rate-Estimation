
import SwiftUI
import UniformTypeIdentifiers

// MARK: - PPG CSV Document

struct PPGCSVDocument: FileDocument {

    // The document will be exported as a CSV file.

    static var readableContentTypes: [UTType] {
        [.commaSeparatedText]
    }

    let csvText: String

    // MARK: - Create CSV from Camera Samples

    init(samples: [PPGSample]) {

        var rows: [String] = [
            "timestamp_seconds,red_mean_intensity"
        ]

        guard let firstTimestamp = samples.first?.timestamp else {

            csvText = rows.joined(separator: "\n") + "\n"
            return
        }

        for sample in samples {

            // Convert absolute camera timestamps
            // into elapsed time from the first sample.

            let relativeTimestamp =
                sample.timestamp - firstTimestamp

            let timestampText = String(
                format: "%.6f",
                locale: Locale(identifier: "en_US_POSIX"),
                arguments: [relativeTimestamp]
            )

            let intensityText = String(
                format: "%.3f",
                locale: Locale(identifier: "en_US_POSIX"),
                arguments: [sample.redMean]
            )

            let row = "\(timestampText),\(intensityText)"

            rows.append(row)
        }

        csvText = rows.joined(separator: "\n") + "\n"
    }

    // MARK: - Read Existing CSV

    init(configuration: ReadConfiguration) throws {

        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8) else {

            throw CocoaError(.fileReadCorruptFile)
        }

        csvText = text
    }

    // MARK: - Generate Exported File

    func fileWrapper(
        configuration: WriteConfiguration
    ) throws -> FileWrapper {

        let data = Data(csvText.utf8)

        return FileWrapper(
            regularFileWithContents: data
        )
    }
}
