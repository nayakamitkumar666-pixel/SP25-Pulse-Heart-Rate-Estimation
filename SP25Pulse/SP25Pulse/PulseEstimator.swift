import Foundation

/// One camera-derived red-channel sample.
/// `timestamp` must be the presentation timestamp from the camera frame.
struct PPGEstimatorSample {
    let timestamp: Double
    let redMean: Double
}

/// Result from one rolling analysis window.
struct PulseEstimate {
    let bpm: Double
    let frequencyHz: Double
    let qualityScore: Double
    let sampleRateHz: Double
}

enum PulseEstimator {
    // Small, explainable first-version settings for the SP25 prototype.
    static let windowDuration: Double = 15.0
    static let minimumDuration: Double = 12.0
    static let minimumSamples: Int = 250

    // Analysis band: 0.75–3.0 Hz = 45–180 BPM.
    // This is an implementation search range, not a medical reference range.
    static let minimumFrequency: Double = 0.75
    static let maximumFrequency: Double = 3.0

    /// Returns nil when there is not enough data, timestamps are invalid,
    /// the spectrum is too weak, or the peak is too close to a search-band edge.
    static func estimate(samples allSamples: [PPGEstimatorSample]) -> PulseEstimate? {
        let validSamples = allSamples
            .filter { $0.timestamp.isFinite && $0.redMean.isFinite }
            .sorted { $0.timestamp < $1.timestamp }

        guard let latest = validSamples.last else { return nil }

        let cutoff = latest.timestamp - windowDuration
        let samples = validSamples.filter { $0.timestamp >= cutoff }

        guard samples.count >= minimumSamples,
              let first = samples.first,
              let last = samples.last else {
            return nil
        }

        let duration = last.timestamp - first.timestamp
        guard duration >= minimumDuration, duration > 0 else { return nil }

        let relativeTimes = samples.map { $0.timestamp - first.timestamp }
        let values = samples.map(\.redMean)
        let observedCount = values.count
        // Reject recordings with excessive intensity variation.
        let rawMean = values.reduce(0.0, +) / Double(observedCount)

        let rawVariance = values.reduce(0.0) { total, value in
            let difference = value - rawMean
            return total + difference * difference
        } / Double(observedCount)

        let relativeVariation =
            sqrt(rawVariance) / max(abs(rawMean), 1e-9)

        // Prototype motion/exposure stability gate.
        guard relativeVariation <= 0.05 else {
            return nil
        }

        // FFT requires uniformly spaced samples. Check timestamps and estimate
        // the average sample rate from the actual frame timestamps.
        var intervals = [Double]()
        intervals.reserveCapacity(max(0, observedCount - 1))
        for index in 1..<observedCount {
            let interval = relativeTimes[index] - relativeTimes[index - 1]
            guard interval > 0, interval.isFinite, interval <= 0.25 else {
                return nil
            }
            intervals.append(interval)
        }
        // Reject unusually large camera frame gaps.
        let sortedIntervals = intervals.sorted()

        let medianInterval =
            sortedIntervals[sortedIntervals.count / 2]

        guard intervals.allSatisfy({
            $0 <= medianInterval * 1.5
        }) else {
            return nil
        }

        let sampleRate = Double(observedCount - 1) / duration
        guard sampleRate >= 10.0, sampleRate.isFinite else { return nil }

        // 1. Remove a least-squares straight-line trend (baseline drift).
        let meanTime = relativeTimes.reduce(0, +) / Double(observedCount)
        let meanValue = values.reduce(0, +) / Double(observedCount)

        var covariance = 0.0
        var timeVariance = 0.0
        for index in 0..<observedCount {
            let deltaTime = relativeTimes[index] - meanTime
            covariance += deltaTime * (values[index] - meanValue)
            timeVariance += deltaTime * deltaTime
        }

        let slope = timeVariance > 0 ? covariance / timeVariance : 0.0
        let intercept = meanValue - slope * meanTime
        let detrended = (0..<observedCount).map { index in
            values[index] - (intercept + slope * relativeTimes[index])
        }

        // 2. Resample by linear interpolation onto a uniform time grid.
        var uniform = [Double](repeating: 0, count: observedCount)
        var rightIndex = 0

        for index in 0..<observedCount {
            let targetTime = duration * Double(index) / Double(observedCount - 1)

            while rightIndex < observedCount - 1 && relativeTimes[rightIndex] < targetTime {
                rightIndex += 1
            }

            if rightIndex == 0 {
                uniform[index] = detrended[0]
            } else {
                let leftIndex = rightIndex - 1
                let leftTime = relativeTimes[leftIndex]
                let rightTime = relativeTimes[rightIndex]
                let span = rightTime - leftTime
                let fraction = span > 0 ? (targetTime - leftTime) / span : 0.0
                uniform[index] = detrended[leftIndex]
                    + fraction * (detrended[rightIndex] - detrended[leftIndex])
            }
        }

        // 3. Apply a Hann window before frequency analysis.
        var windowed = [Double](repeating: 0, count: observedCount)
        var signalEnergy = 0.0

        for index in 0..<observedCount {
            let hann = 0.5 * (1.0 - cos(2.0 * Double.pi * Double(index) / Double(observedCount - 1)))
            let value = uniform[index] * hann
            windowed[index] = value
            signalEnergy += value * value
        }

        guard signalEnergy > 1.0e-8, signalEnergy.isFinite else { return nil }

        // 4. Compute a radix-2 FFT. Zero padding gives a finer display grid;
        // it does not add new information to the original recording.
        var fftSize = 1
        while fftSize < observedCount { fftSize <<= 1 }
        fftSize = max(512, fftSize)

        var real = [Double](repeating: 0, count: fftSize)
        var imaginary = [Double](repeating: 0, count: fftSize)
        for index in windowed.indices {
            real[index] = windowed[index]
        }
        radix2FFT(real: &real, imaginary: &imaginary)

        let binWidth = sampleRate / Double(fftSize)
        let firstBin = max(1, Int(ceil(minimumFrequency / binWidth)))
        let lastBin = min(fftSize / 2 - 1, Int(floor(maximumFrequency / binWidth)))
        guard firstBin <= lastBin else { return nil }

        let bins = Array(firstBin...lastBin)
        let powers = bins.map { real[$0] * real[$0] + imaginary[$0] * imaginary[$0] }
        guard let peakIndex = powers.indices.max(by: { powers[$0] < powers[$1] }) else {
            return nil
        }

        let peakPower = powers[peakIndex]
        guard peakPower.isFinite, peakPower > 0 else { return nil }

        // Avoid reporting a peak sitting right on the analysis-band edge.
        // Such peaks are often caused by drift or an out-of-band signal.
        var fractionalBin = Double(bins[peakIndex])
        let rawFrequency = fractionalBin * binWidth
        let edgeGuard = 1.25 * binWidth
        guard rawFrequency > minimumFrequency + edgeGuard,
              rawFrequency < maximumFrequency - edgeGuard else {
            return nil
        }

        // 5. Parabolic interpolation around the logarithmic spectrum peak.
        if peakIndex > 0 && peakIndex < powers.count - 1 {
            let left = log(max(powers[peakIndex - 1], 1.0e-12))
            let centre = log(max(powers[peakIndex], 1.0e-12))
            let right = log(max(powers[peakIndex + 1], 1.0e-12))
            let denominator = left - 2.0 * centre + right

            if abs(denominator) > 1.0e-12 {
                let offset = 0.5 * (left - right) / denominator
                fractionalBin += max(-1.0, min(1.0, offset))
            }
        }

        // Heuristic signal-quality score: dominant power / median in-band power.
        // This is a simple prototype indicator, not a clinically validated metric.
        let sortedPowers = powers.sorted()
        let medianPower = sortedPowers[sortedPowers.count / 2]
        let qualityScore = peakPower / max(medianPower, 1.0e-12)
        guard qualityScore >= 4.0, qualityScore.isFinite else { return nil }

        let frequency = fractionalBin * binWidth
        let bpm = frequency * 60.0
        guard bpm.isFinite,
              bpm >= minimumFrequency * 60.0,
              bpm <= maximumFrequency * 60.0 else {
            return nil
        }
        // Confirm the FFT estimate using autocorrelation.
        guard let autocorrelation = autocorrelationEstimate(
            signal: uniform,
            sampleRate: sampleRate
        ),
        abs(bpm - autocorrelation.bpm) <= 6.0 else {
            return nil
        }
        return PulseEstimate(
            bpm: bpm,
            frequencyHz: frequency,
            qualityScore: qualityScore,
            sampleRateHz: sampleRate
        )
    }
    // MARK: - Autocorrelation Confirmation

    private static func autocorrelationEstimate(
        signal: [Double],
        sampleRate: Double
    ) -> (bpm: Double, peakCorrelation: Double)? {

        guard signal.count > 4,
              sampleRate.isFinite,
              sampleRate > 0 else {
            return nil
        }

        let mean = signal.reduce(0.0, +) /
            Double(signal.count)

        let centered = signal.map { $0 - mean }

        let totalEnergy = centered.reduce(0.0) {
            $0 + $1 * $1
        }

        guard totalEnergy.isFinite,
              totalEnergy > 1e-12 else {
            return nil
        }

        let minimumLag = max(
            1,
            Int(ceil(sampleRate / maximumFrequency))
        )

        let maximumLag = min(
            centered.count - 2,
            Int(floor(sampleRate / minimumFrequency))
        )

        guard maximumLag > minimumLag + 1 else {
            return nil
        }

        var correlations = [Double](
            repeating: 0,
            count: maximumLag + 1
        )

        for lag in 0...maximumLag {

            var sum = 0.0

            for index in 0..<(centered.count - lag) {
                sum += centered[index] *
                    centered[index + lag]
            }

            correlations[lag] = sum / totalEnergy
        }

        var bestLag: Int?
        var bestCorrelation = -Double.infinity

        for lag in (minimumLag + 1)..<maximumLag {

            let value = correlations[lag]

            if value >= correlations[lag - 1] &&
               value > correlations[lag + 1] &&
               value > bestCorrelation {

                bestLag = lag
                bestCorrelation = value
            }
        }

        guard let lag = bestLag,
              bestCorrelation >= 0.30 else {
            return nil
        }

        var refinedLag = Double(lag)

        let left = correlations[lag - 1]
        let centre = correlations[lag]
        let right = correlations[lag + 1]

        let denominator = left - 2.0 * centre + right

        if abs(denominator) > 1e-12 {

            let offset =
                0.5 * (left - right) / denominator

            refinedLag += max(-1.0, min(1.0, offset))
        }

        guard refinedLag > 0 else {
            return nil
        }

        let frequency = sampleRate / refinedLag
        let bpm = frequency * 60.0

        guard bpm.isFinite,
              bpm >= minimumFrequency * 60.0,
              bpm <= maximumFrequency * 60.0 else {
            return nil
        }

        return (
            bpm: bpm,
            peakCorrelation: bestCorrelation
        )
    }
    static func qualityDescription(score: Double) -> String {
        if score >= 8.0 { return "Good signal — keep holding still" }
        if score >= 4.0 { return "Fair signal — keep holding still" }
        return "Weak signal — adjust your fingertip"
    }

    /// In-place radix-2 Cooley–Tukey forward FFT.
    private static func radix2FFT(real: inout [Double], imaginary: inout [Double]) {
        let count = real.count
        guard count > 1,
              count & (count - 1) == 0,
              imaginary.count == count else {
            return
        }

        // Bit-reversal permutation.
        var j = 0
        for i in 1..<count {
            var bit = count >> 1
            while (j & bit) != 0 {
                j ^= bit
                bit >>= 1
            }
            j ^= bit
            if i < j {
                real.swapAt(i, j)
                imaginary.swapAt(i, j)
            }
        }

        // Butterfly stages.
        var length = 2
        while length <= count {
            let angle = -2.0 * Double.pi / Double(length)
            let stageReal = cos(angle)
            let stageImaginary = sin(angle)
            let halfLength = length / 2

            for start in stride(from: 0, to: count, by: length) {
                var twiddleReal = 1.0
                var twiddleImaginary = 0.0

                for offset in 0..<halfLength {
                    let even = start + offset
                    let odd = even + halfLength

                    let oddReal = real[odd] * twiddleReal - imaginary[odd] * twiddleImaginary
                    let oddImaginary = real[odd] * twiddleImaginary + imaginary[odd] * twiddleReal
                    let evenReal = real[even]
                    let evenImaginary = imaginary[even]

                    real[even] = evenReal + oddReal
                    imaginary[even] = evenImaginary + oddImaginary
                    real[odd] = evenReal - oddReal
                    imaginary[odd] = evenImaginary - oddImaginary

                    let nextTwiddleReal = twiddleReal * stageReal - twiddleImaginary * stageImaginary
                    twiddleImaginary = twiddleReal * stageImaginary + twiddleImaginary * stageReal
                    twiddleReal = nextTwiddleReal
                }
            }
            length <<= 1
        }
    }
}

