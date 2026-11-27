
import SwiftUI

struct ContentView: View {

    @State private var isSimulationRunning = false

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

    var body: some View {

        ZStack {
            backgroundColor
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {

                    // MARK: - Header

                    HStack {
                        VStack(alignment: .leading, spacing: 5) {

                            Text("SP25 PULSE")
                                .font(.system(
                                    size: 13,
                                    weight: .bold,
                                    design: .rounded
                                ))
                                .tracking(2)
                                .foregroundStyle(.green)

                            Text("Heart Rate Monitor")
                                .font(.system(
                                    size: 27,
                                    weight: .bold
                                ))
                                .foregroundStyle(.white)

                            Text("Camera-based PPG Signal Processing")
                                .font(.subheadline)
                                .foregroundStyle(.gray)
                        }

                        Spacer()

                        Image(systemName: "heart.fill")
                            .font(.system(size: 27))
                            .foregroundStyle(.green)
                    }

                    // MARK: - Measurement Status

                    HStack(spacing: 8) {

                        Circle()
                            .fill(
                                isSimulationRunning
                                ? Color.green
                                : Color.gray
                            )
                            .frame(width: 9, height: 9)

                        Text(
                            isSimulationRunning
                            ? "Simulation running"
                            : "Ready to measure"
                        )
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)

                        Spacer()

                        Text("DEMO")
                            .font(.caption2.bold())
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Color.orange.opacity(0.15)
                            )
                            .clipShape(Capsule())
                    }
                    .padding(15)
                    .background(cardColor)
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    // MARK: - Heart Rate Card

                    VStack(alignment: .leading, spacing: 12) {

                        Text("HEART RATE")
                            .font(.caption.bold())
                            .tracking(1.5)
                            .foregroundStyle(.gray)

                        HStack(alignment: .firstTextBaseline, spacing: 8) {

                            Text(
                                isSimulationRunning ? "72" : "--"
                            )
                            .font(.system(
                                size:  60,
                                weight: .bold,
                                design: .rounded
                            ))
                            .foregroundStyle(.white)

                            Text("BPM")
                                .font(.headline)
                                .foregroundStyle(.gray)
                        }

                        Text(
                            isSimulationRunning
                            ? "Illustrative simulated reading"
                            : "No measurement available"
                        )
                        .font(.caption)
                        .foregroundStyle(.gray)

                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(cardColor)
                    .clipShape(RoundedRectangle(cornerRadius: 20))

                    // MARK: - PPG Waveform

                    VStack(alignment: .leading, spacing: 14) {

                        HStack {
                            Text("PPG Signal")
                                .font(.headline)
                                .foregroundStyle(.white)

                            Spacer()

                            Text(
                                isSimulationRunning
                                ? "SIMULATED"
                                : "NO DATA"
                            )
                            .font(.caption2.bold())
                            .foregroundStyle(.green)
                        }

                        PPGWaveform(
                            phaseShift: isSimulationRunning
                            ? Date.timeIntervalSinceReferenceDate * 2.0
                            : 0
                        )
                        .frame(height: 140)

                        Text(
                            isSimulationRunning
                            ? "Generated demonstration waveform"
                            : "Start the simulation to preview a waveform"
                        )
                        .font(.caption)
                        .foregroundStyle(.gray)
                    }
                    .padding(18)
                    .background(cardColor)
                    .clipShape(RoundedRectangle(cornerRadius: 20))

                    // MARK: - Signal Information

                    VStack(alignment: .leading, spacing: 12) {

                        Text("MEASUREMENT INFORMATION")
                            .font(.caption.bold())
                            .tracking(1)
                            .foregroundStyle(.gray)

                        informationRow(
                            title: "Input source",
                            value: isSimulationRunning
                            ? "Synthetic signal"
                            : "Not connected"
                        )

                        Divider()
                            .overlay(Color.white.opacity(0.12))

                        informationRow(
                            title: "Signal quality",
                            value: isSimulationRunning
                            ? "Demonstration"
                            : "Not available"
                        )

                        Divider()
                            .overlay(Color.white.opacity(0.12))

                        informationRow(
                            title: "Camera",
                            value: "Not yet integrated"
                        )
                    }
                    .padding(18)
                    .background(cardColor)
                    .clipShape(RoundedRectangle(cornerRadius: 20))

                    // MARK: - Simulation Button

                    Button {
                        isSimulationRunning.toggle()
                    } label: {

                        HStack(spacing: 10) {

                            Image(
                                systemName: isSimulationRunning
                                ? "stop.fill"
                                : "play.fill"
                            )

                            Text(
                                isSimulationRunning
                                ? "Stop Simulation"
                                : "Start Signal Simulation"
                            )
                            .fontWeight(.semibold)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(17)
                        .background(
                            isSimulationRunning
                            ? Color.red.opacity(0.8)
                            : Color.green.opacity(0.8)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }

                    // MARK: - Disclaimer

                    Text(
                        "Educational demonstration only. " +
                        "Simulated values are not actual heart-rate measurements."
                    )
                    .font(.caption2)
                    .foregroundStyle(.gray)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 12)
                }
                .padding(20)
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Information Row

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

// MARK: - PPG Waveform View

struct PPGWaveform: View {

    let phaseShift: Double

    var body: some View {

        Canvas { context, size in

            // Background grid

            var grid = Path()

            for x in stride(
                from: 0.0,
                through: Double(size.width),
                by: 30.0
            ) {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(
                    to: CGPoint(x: x, y: size.height)
                )
            }

            for y in stride(
                from: 0.0,
                through: Double(size.height),
                by: 30.0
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

            // Synthetic PPG-like waveform

            var waveform = Path()

            let pointCount = max(Int(size.width), 2)
            let twoPi = 2.0 * Double.pi

            for index in 0...pointCount {

                let progress =
                    Double(index) / Double(pointCount)

                let phase =
                    progress * twoPi * 3.0 + phaseShift

                let pulsePhase =
                    phase.truncatingRemainder(dividingBy: twoPi)

                let systolicPeak = exp(
                    -pow((pulsePhase - 1.0) / 0.16, 2)
                ) * 0.65

                let secondaryPeak = exp(
                    -pow((pulsePhase - 2.1) / 0.25, 2)
                ) * 0.15

                let value =
                    systolicPeak +
                    secondaryPeak +
                    sin(phase) * 0.035

                let x =
                    CGFloat(progress) * size.width

                let y =
                    size.height * 0.68 -
                    CGFloat(value) * size.height * 0.55

                let point = CGPoint(x: x, y: y)

                if index == 0 {
                    waveform.move(to: point)
                } else {
                    waveform.addLine(to: point)
                }
            }

            context.stroke(
                waveform,
                with: .color(.green),
                style: StrokeStyle(
                    lineWidth: 2.5,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
        }
    }
}

// MARK: - Preview

#Preview {
    ContentView()
}
