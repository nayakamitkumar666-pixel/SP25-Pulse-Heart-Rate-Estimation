
import SwiftUI
import UniformTypeIdentifiers
struct ContentView: View {

    @StateObject private var cameraManager = CameraManager()

    @State private var isSimulationRunning = false
    @State private var isExportingCSV = false
    @State private var csvExportMessage: String?

    private let backgroundColor = Color(
        red: 0.035,
        green: 0.065,
        blue: 0.11
    )

    private let cardColor = Color(
        red: 0.075,
        green: 0.12,
        blue: 0.18
    )

    private var cameraValues: [Double] {
        cameraManager.samples.map(\.redMean)
    }

    var body: some View {

        ZStack {

            backgroundColor
                .ignoresSafeArea()

            ScrollView {

                VStack(alignment: .leading, spacing: 20) {

                    // MARK: Header

                    HStack {

                        VStack(alignment: .leading, spacing: 5) {

                            Text("SP25 PULSE")
                                .font(.caption.bold())
                                .tracking(2)
                                .foregroundStyle(.green)

                            Text("Heart Rate Monitor")
                                .font(.title.bold())
                                .foregroundStyle(.white)

                            Text("Camera-based PPG Signal Processing")
                                .font(.caption)
                                .foregroundStyle(.gray)
                        }

                        Spacer()

                        Image(systemName: "heart.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(.green)
                    }

                    // MARK: Status

                    HStack(spacing: 9) {

                        Circle()
                            .fill(statusColor)
                            .frame(width: 9, height: 9)

                        Text(statusText)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)

                        Spacer()

                        Text(
                            cameraManager.isRunning
                            ? "LIVE CAMERA"
                            : (isSimulationRunning ? "DEMO" : "READY")
                        )
                        .font(.caption2.bold())
                        .foregroundStyle(
                            cameraManager.isRunning
                            ? .green
                            : .orange
                        )
                    }
                    .padding(15)
                    .background(cardColor)
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    // MARK: Heart Rate

                    VStack(alignment: .leading, spacing: 12) {

                        Text("HEART RATE")
                            .font(.caption.bold())
                            .tracking(1.5)
                            .foregroundStyle(.gray)

                        HStack(alignment: .firstTextBaseline, spacing: 8) {

                            Text(heartRateValue)
                            .font(.system(
                                size: 60,
                                weight: .bold,
                                design: .rounded
                            ))
                            .foregroundStyle(.white)

                            Text("BPM")
                                .font(.headline)
                                .foregroundStyle(.gray)
                        }

                        Text(heartRateDescription)
                            .font(.caption)
                            .foregroundStyle(.gray)
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(cardColor)
                    .clipShape(RoundedRectangle(cornerRadius: 20))

                    // MARK: PPG Signal

                    VStack(alignment: .leading, spacing: 14) {

                        HStack {

                            Text("PPG Signal")
                                .font(.headline)
                                .foregroundStyle(.white)

                            Spacer()

                            Text(signalLabel)
                                .font(.caption2.bold())
                                .foregroundStyle(.green)
                        }

                        if cameraManager.isRunning {

                            MeasuredWaveform(values: cameraValues)
                                .frame(height: 145)

                            Text(
                                "Raw red-channel intensity • " +
                                "\(cameraManager.samples.count) samples"
                            )
                            .font(.caption)
                            .foregroundStyle(.gray)

                        } else if isSimulationRunning {

                            PPGWaveform(
                                phaseShift: Date.timeIntervalSinceReferenceDate * 2
                            )
                            .frame(height: 145)

                            Text("Generated demonstration waveform")
                                .font(.caption)
                                .foregroundStyle(.gray)

                        } else {

                            MeasuredWaveform(values: [])
                                .frame(height: 145)

                            Text("Start camera capture to acquire a signal")
                                .font(.caption)
                                .foregroundStyle(.gray)
                        }
                    }
                    .padding(18)
                    .background(cardColor)
                    .clipShape(RoundedRectangle(cornerRadius: 20))

                    // MARK: Measurement Information

                    VStack(alignment: .leading, spacing: 13) {

                        Text("MEASUREMENT INFORMATION")
                            .font(.caption.bold())
                            .tracking(1)
                            .foregroundStyle(.gray)

                        informationRow(
                            title: "Input source",
                            value: cameraManager.isRunning
                                ? "iPhone rear camera"
                                : (isSimulationRunning
                                    ? "Synthetic signal"
                                    : "Not connected")
                        )

                        Divider().overlay(Color.white.opacity(0.1))

                        informationRow(
                            title: "Signal quality",
                            value: cameraManager.isRunning
                                ? cameraManager.signalQualityMessage
                                : (isSimulationRunning
                                    ? "Demonstration"
                                    : "Not available")
                        )
                        Divider().overlay(Color.white.opacity(0.1))

                        informationRow(
                            title: "Flashlight",
                            value: cameraManager.isTorchOn
                                ? "ON"
                                : "OFF"
                        )

                        Divider().overlay(Color.white.opacity(0.1))

                        informationRow(
                            title: "Camera status",
                            value: cameraManager.isRunning
                                ? "Capturing frames"
                                : "Stopped"
                        )
                    }
                    .padding(18)
                    .background(cardColor)
                    .clipShape(RoundedRectangle(cornerRadius: 20))

                    // MARK: Camera Button

                    Button {

                        if cameraManager.isRunning {

                            cameraManager.stopCapture()

                        } else {

                            isSimulationRunning = false
                            cameraManager.startCapture()
                        }

                    } label: {

                        HStack(spacing: 10) {

                            Image(
                                systemName: cameraManager.isRunning
                                    ? "stop.fill"
                                    : "camera.fill"
                            )

                            Text(
                                cameraManager.isRunning
                                    ? "Stop Camera Measurement"
                                    : "Start Camera Measurement"
                            )
                            .fontWeight(.semibold)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(17)
                        .background(
                            cameraManager.isRunning
                                ? Color.red
                                : Color.green.opacity(0.85)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }

                    // MARK: Simulation Button

                    Button {

                        if cameraManager.isRunning {
                            cameraManager.stopCapture()
                        }

                        isSimulationRunning.toggle()

                    } label: {

                        Text(
                            isSimulationRunning
                                ? "Stop Simulation"
                                : "Try Synthetic Demo"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.green)
                        .frame(maxWidth: .infinity)
                        .padding(13)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(Color.green.opacity(0.5), lineWidth: 1)
                        )
                    }
                    
                    // MARK: - Export PPG Data

                    Button {

                        guard !cameraManager.samples.isEmpty else {
                            return
                        }

                        csvExportMessage = nil
                        isExportingCSV = true

                    } label: {

                        HStack(spacing: 10) {

                            Image(systemName: "square.and.arrow.down")

                            Text("Export Raw PPG Data (CSV)")
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(16)
                        .background(Color.blue.opacity(0.85))
                        .clipShape(RoundedRectangle(cornerRadius: 15))
                    }
                    .disabled(cameraManager.samples.isEmpty)
                    .opacity(cameraManager.samples.isEmpty ? 0.45 : 1.0)

                    if let csvExportMessage {

                        Text(csvExportMessage)
                            .font(.caption)
                            .foregroundStyle(.gray)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }


                    // MARK: Status Message

                    Text(cameraManager.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.gray)
                        .frame(maxWidth: .infinity)

                    // MARK: Disclaimer

                    Text(
                        "Educational signal-processing project. " +
                        "Raw camera intensity is not a validated heart-rate measurement."
                    )
                    .font(.caption2)
                    .foregroundStyle(.gray)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 15)
                }
                .padding(20)
            }
        }
        
        .preferredColorScheme(.dark)

        .fileExporter(
            isPresented: $isExportingCSV,
            document: PPGCSVDocument(
                samples: cameraManager.samples
            ),
            contentType: .commaSeparatedText,
            defaultFilename: "SP25Pulse_Raw_PPG_Data"
        ) { result in

            switch result {

            case .success(let url):
                csvExportMessage =
                    "CSV saved: \(url.lastPathComponent)"

            case .failure(let error):
                csvExportMessage =
                    "Export failed: \(error.localizedDescription)"
            }
        }

        .onDisappear {
            cameraManager.stopCapture()
        }

    }

    // MARK: Computed Properties
    private var heartRateValue: String {

        if cameraManager.isRunning {

            guard let bpm = cameraManager.estimatedBPM else {
                return "--"
            }

            return "\(Int(bpm.rounded()))"
        }

        return isSimulationRunning ? "72" : "--"
    }

    private var statusColor: Color {

        if cameraManager.isRunning {
            return .green
        }

        return isSimulationRunning ? .orange : .gray
    }

    private var statusText: String {

        if cameraManager.isRunning {
            return "Camera capture active"
        }

        if isSimulationRunning {
            return "Simulation running"
        }

        return cameraManager.statusMessage
    }

    private var signalLabel: String {

        if cameraManager.isRunning {
            return "RAW CAMERA DATA"
        }

        return isSimulationRunning ? "SIMULATED" : "NO DATA"
    }

    private var heartRateDescription: String {

        if cameraManager.isRunning {

            return cameraManager.estimatedBPM == nil
                ? "Waiting for usable signal"
                : "Estimated from camera PPG"
        }

        if isSimulationRunning {
            return "Illustrative simulated reading"
        }

        return "No measurement available"
    }

    // MARK: Information Row

    private func informationRow(
        title: String,
        value: String
    ) -> some View {

        HStack {

            Text(title)
                .foregroundStyle(.gray)

            Spacer()

            Text(value)
                .foregroundStyle(.white)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }
}

// MARK: - Measured Signal Waveform

struct MeasuredWaveform: View {

    let values: [Double]

    var body: some View {

        Canvas { context, size in

            // Draw background grid.

            var grid = Path()

            for x in stride(
                from: 0.0,
                through: Double(size.width),
                by: 26.0
            ) {

                grid.move(to: CGPoint(x: x, y: 0))

                grid.addLine(
                    to: CGPoint(x: x, y: size.height)
                )
            }

            for y in stride(
                from: 0.0,
                through: Double(size.height),
                by: 29.0
            ) {

                grid.move(to: CGPoint(x: 0, y: y))

                grid.addLine(
                    to: CGPoint(x: size.width, y: y)
                )
            }

            context.stroke(
                grid,
                with: .color(.white.opacity(0.08)),
                lineWidth: 1
            )

            // Need at least two real samples to draw a line.

            guard values.count >= 2 else {
                return
            }

            let points = Array(values.suffix(240))

            guard let minimum = points.min(),
                  let maximum = points.max() else {
                return
            }

            let range = max(maximum - minimum, 0.000001)

            var waveform = Path()

            for index in points.indices {

                let progress =
                    CGFloat(index) / CGFloat(points.count - 1)

                let normalized =
                    (points[index] - minimum) / range

                let x = progress * size.width

                let y =
                    size.height * (
                        0.90 - CGFloat(normalized) * 0.80
                    )

                let point = CGPoint(x: x, y: y)

                if index == points.startIndex {

                    waveform.move(to: point)

                } else {

                    waveform.addLine(to: point)
                }
            }

            context.stroke(
                waveform,
                with: .color(.green),
                style: StrokeStyle(
                    lineWidth: 2.2,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
        }
    }
}

// MARK: - Synthetic Demo Waveform

struct PPGWaveform: View {

    let phaseShift: Double

    var body: some View {

        Canvas { context, size in

            var path = Path()

            let count = max(Int(size.width), 2)

            let twoPi = 2.0 * Double.pi

            for index in 0...count {

                let progress =
                    Double(index) / Double(count)

                let phase =
                    progress * twoPi * 3 + phaseShift

                let pulsePhase =
                    phase.truncatingRemainder(dividingBy: twoPi)

                let primary = exp(
                    -pow((pulsePhase - 1.0) / 0.16, 2)
                ) * 0.65

                let secondary = exp(
                    -pow((pulsePhase - 2.1) / 0.25, 2)
                ) * 0.15

                let value =
                    primary + secondary + sin(phase) * 0.035

                let x = CGFloat(progress) * size.width

                let y =
                    size.height * 0.68 -
                    CGFloat(value) * size.height * 0.55

                let point = CGPoint(x: x, y: y)

                if index == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }

            context.stroke(
                path,
                with: .color(.green),
                lineWidth: 2.5
            )
        }
    }
}

// MARK: Preview

#Preview {
    ContentView()
}
