
import Foundation
import AVFoundation
import CoreVideo
import CoreMedia
import Combine

// MARK: - PPG Sample Model

struct PPGSample: Identifiable {
    let id = UUID()
    let timestamp: TimeInterval
    let redMean: Double
}

// MARK: - Camera Errors

private enum CameraManagerError: LocalizedError {
    case rearCameraUnavailable
    case cannotAddCameraInput
    case cannotAddVideoOutput
    case flashlightUnavailable

    var errorDescription: String? {
        switch self {
        case .rearCameraUnavailable:
            return "Rear camera is unavailable."

        case .cannotAddCameraInput:
            return "Cannot add the camera input."

        case .cannotAddVideoOutput:
            return "Cannot add the video output."

        case .flashlightUnavailable:
            return "Camera flashlight is unavailable."
        }
    }
}

// MARK: - Camera Manager

final class CameraManager: NSObject,
                           ObservableObject,
                           AVCaptureVideoDataOutputSampleBufferDelegate {

    // MARK: Published Properties

    @Published private(set) var isAuthorized = false
    @Published private(set) var isRunning = false
    @Published private(set) var isTorchOn = false

    @Published private(set) var statusMessage =
        "Camera is not running."

    @Published private(set) var samples: [PPGSample] = []

    @Published private(set) var latestRedMean: Double?
    @Published private(set) var estimatedBPM: Double?

    @Published private(set) var signalQualityMessage =
        "Waiting for camera data."

    // MARK: Camera Properties

    private let captureSession = AVCaptureSession()

    private let sessionQueue = DispatchQueue(
        label: "com.sp25pulse.camera.session"
    )

    private let videoQueue = DispatchQueue(
        label: "com.sp25pulse.camera.video",
        qos: .userInitiated
    )

    private var activeCamera: AVCaptureDevice?

    private var videoOutput: AVCaptureVideoDataOutput?

    private var isSessionConfigured = false

    // These properties are accessed only on videoQueue.

    private var recentSamples: [PPGSample] = []

    private var lastPublishedTimestamp: TimeInterval = 0
    // DSP estimation tracking. Accessed only on videoQueue.

    private var lastEstimateTimestamp: TimeInterval = 0

    private var recentBPMEstimates: [Double] = []

    private let maximumStoredSamples = 900

    // MARK: - Start Camera

    func startCapture() {

        let permissionStatus =
            AVCaptureDevice.authorizationStatus(for: .video)

        switch permissionStatus {

        case .authorized:

            DispatchQueue.main.async {
                self.isAuthorized = true
            }

            sessionQueue.async { [weak self] in
                self?.configureAndStartSession()
            }

        case .notDetermined:

            AVCaptureDevice.requestAccess(for: .video) {
                [weak self] granted in

                guard let self = self else { return }

                DispatchQueue.main.async {
                    self.isAuthorized = granted
                }

                if granted {
                    self.sessionQueue.async {
                        self.configureAndStartSession()
                    }
                } else {
                    self.setStatus(
                        "Camera permission was denied."
                    )
                }
            }

        case .denied:

            setStatus(
                "Camera access denied. Enable it in Settings."
            )

        case .restricted:

            setStatus(
                "Camera access is restricted on this device."
            )

        @unknown default:

            setStatus(
                "Unknown camera permission status."
            )
        }
    }

    // MARK: - Configure Camera Session

    private func configureSession() -> Bool {

        captureSession.beginConfiguration()

        defer {
            captureSession.commitConfiguration()
        }

        // Use a relatively small video resolution for processing.

        if captureSession.canSetSessionPreset(.vga640x480) {
            captureSession.sessionPreset = .vga640x480
        }

        // Select the physical iPhone rear camera.

        guard let camera = AVCaptureDevice.default(
            .builtInWideAngleCamera,
            for: .video,
            position: .back
        ) else {

            setStatus(
                CameraManagerError.rearCameraUnavailable
                    .localizedDescription
            )

            return false
        }

        do {

            // Create camera input.

            let input = try AVCaptureDeviceInput(
                device: camera
            )

            guard captureSession.canAddInput(input) else {

                setStatus(
                    CameraManagerError.cannotAddCameraInput
                        .localizedDescription
                )

                return false
            }

            captureSession.addInput(input)

            // Create video output.

            let output = AVCaptureVideoDataOutput()

            // BGRA pixel format:
            // Byte 0 = Blue
            // Byte 1 = Green
            // Byte 2 = Red
            // Byte 3 = Alpha

            output.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String:
                    Int(kCVPixelFormatType_32BGRA)
            ]

            output.alwaysDiscardsLateVideoFrames = true

            // Receive camera frames on a serial background queue.

            output.setSampleBufferDelegate(
                self,
                queue: videoQueue
            )

            guard captureSession.canAddOutput(output) else {

                output.setSampleBufferDelegate(
                    nil,
                    queue: nil
                )

                captureSession.removeInput(input)

                setStatus(
                    CameraManagerError.cannotAddVideoOutput
                        .localizedDescription
                )

                return false
            }

            captureSession.addOutput(output)

            activeCamera = camera
            videoOutput = output

            return true

        } catch {

            setStatus(
                "Camera configuration failed: " +
                error.localizedDescription
            )

            return false
        }
    }

    // MARK: - Start Configured Session

    private func configureAndStartSession() {

        guard !captureSession.isRunning else {
            setStatus("Camera is already running.")
            return
        }

        if !isSessionConfigured {

            guard configureSession() else {
                return
            }

            isSessionConfigured = true
        }

        guard let camera = activeCamera else {
            setStatus("Camera device is unavailable.")
            return
        }

        // Reset the previous measurement buffer.
        videoQueue.async { [weak self] in
            self?.recentSamples.removeAll()
            self?.lastPublishedTimestamp = 0
            self?.lastEstimateTimestamp = 0
            self?.recentBPMEstimates.removeAll()
        }

        // Start camera capture.

        captureSession.startRunning()

        // Enable the flashlight after starting the session.

        var torchEnabled = false
        var torchMessage = "Camera running. Flashlight enabled."

        do {

            try turnTorchOn(for: camera)

            torchEnabled = true

        } catch {

            torchMessage =
                "Camera running, but flashlight unavailable: " +
                error.localizedDescription
        }

        DispatchQueue.main.async {

            self.isRunning = self.captureSession.isRunning

            self.isTorchOn = torchEnabled

            self.samples.removeAll()

            self.latestRedMean = nil
            self.estimatedBPM = nil
            self.signalQualityMessage = "Collecting PPG signal..."

            self.statusMessage = torchMessage
        }
    }

    // MARK: - Flashlight Control

    private func turnTorchOn(
        for camera: AVCaptureDevice
    ) throws {

        guard camera.hasTorch,
              camera.isTorchModeSupported(.on) else {

            throw CameraManagerError.flashlightUnavailable
        }

        try camera.lockForConfiguration()

        defer {
            camera.unlockForConfiguration()
        }

        // Moderate intensity to reduce heat.

        try camera.setTorchModeOn(level: 0.4)
    }

    // MARK: - Stop Camera

    func stopCapture() {

        sessionQueue.async { [weak self] in

            guard let self = self else { return }

            // Switch off the flashlight first.

            if let camera = self.activeCamera,
               camera.hasTorch {

                do {
                    try camera.lockForConfiguration()

                    camera.torchMode = .off

                    camera.unlockForConfiguration()

                } catch {
                    self.setStatus(
                        "Could not switch off flashlight: " +
                        error.localizedDescription
                    )
                }
            }

            // Stop video capture.

            if self.captureSession.isRunning {
                self.captureSession.stopRunning()
            }

            DispatchQueue.main.async {

                self.isRunning = false
                self.isTorchOn = false

                self.statusMessage = "Measurement stopped."
            }
        }
    }

    // MARK: - Process Camera Frames

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {

        // Get image data from the captured frame.

        guard let pixelBuffer =
                CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        // Obtain the frame timestamp.

        let timestamp = CMTimeGetSeconds(
            CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        )

        guard timestamp.isFinite else {
            return
        }

        // Lock pixel memory for reading.

        CVPixelBufferLockBaseAddress(
            pixelBuffer,
            .readOnly
        )

        defer {
            CVPixelBufferUnlockBaseAddress(
                pixelBuffer,
                .readOnly
            )
        }

        guard let baseAddress =
                CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return
        }

        let width = CVPixelBufferGetWidth(pixelBuffer)

        let height = CVPixelBufferGetHeight(pixelBuffer)

        let bytesPerRow =
            CVPixelBufferGetBytesPerRow(pixelBuffer)

        let bytes =
            baseAddress.assumingMemoryBound(to: UInt8.self)

        // Use the central 50% region of the camera frame.

        let startX = width / 4
        let endX = width * 3 / 4

        let startY = height / 4
        let endY = height * 3 / 4

        // Subsample pixels to reduce computation.

        let stepX = max(1, (endX - startX) / 64)

        let stepY = max(1, (endY - startY) / 48)

        var redTotal: UInt64 = 0

        var pixelCount = 0

        for y in stride(
            from: startY,
            to: endY,
            by: stepY
        ) {

            for x in stride(
                from: startX,
                to: endX,
                by: stepX
            ) {

                let offset = y * bytesPerRow + x * 4

                // BGRA layout: red is byte offset 2.

                let redValue = bytes[offset + 2]

                redTotal += UInt64(redValue)

                pixelCount += 1
            }
        }

        guard pixelCount > 0 else {
            return
        }

        // Average red-channel intensity for this frame.

        let meanRed =
            Double(redTotal) / Double(pixelCount)

        let sample = PPGSample(
            timestamp: timestamp,
            redMean: meanRed
        )

        recentSamples.append(sample)

        // Keep a limited rolling buffer.

        if recentSamples.count > maximumStoredSamples {

            recentSamples.removeFirst(
                recentSamples.count - maximumStoredSamples
            )
        }

       
        // Publish camera data and run DSP estimation twice per second.
        if timestamp - lastPublishedTimestamp >= 0.1 {

            lastPublishedTimestamp = timestamp

            let publishedSamples = recentSamples

            var didRunEstimate = false
            var bpmToPublish: Double? = nil
            var qualityToPublish = "Collecting PPG signal..."

            // Run the FFT estimator every 0.5 seconds.
            if timestamp - lastEstimateTimestamp >= 0.5 {

                lastEstimateTimestamp = timestamp
                didRunEstimate = true

                // Convert actual camera samples into DSP input samples.
                let estimatorSamples = recentSamples.map {
                    PPGEstimatorSample(
                        timestamp: $0.timestamp,
                        redMean: $0.redMean
                    )
                }

                // Run the FFT-based estimator.
                if let estimate = PulseEstimator.estimate(
                    samples: estimatorSamples
                ) {

                    // Store the seven latest valid estimates.
                    recentBPMEstimates.append(estimate.bpm)

                    if recentBPMEstimates.count > 7 {
                        recentBPMEstimates.removeFirst(
                            recentBPMEstimates.count - 7
                        )
                    }

                    // Calculate median BPM.
                    let sortedBPM = recentBPMEstimates.sorted()
                    let middle = sortedBPM.count / 2

                    let stableBPM = sortedBPM[middle]

                    // Calculate median absolute deviation.
                    let deviations = sortedBPM
                        .map { abs($0 - stableBPM) }
                        .sorted()

                    let medianDeviation = deviations[middle]

                    // Accept BPM only when recent estimates are consistent.
                    if recentBPMEstimates.count >= 5 &&
                       medianDeviation <= 5.0 {

                        bpmToPublish = stableBPM

                        qualityToPublish =
                            PulseEstimator.qualityDescription(
                                score: estimate.qualityScore
                            )

                    } else {

                        bpmToPublish = nil

                        qualityToPublish =
                            "Signal fluctuating — keep fingertip steady"
                    }
                } else {

                    // Reject unreliable estimates.
                    recentBPMEstimates.removeAll()

                    let recordingDuration: Double

                    if let first = recentSamples.first,
                       let last = recentSamples.last {

                        recordingDuration =
                            last.timestamp - first.timestamp

                    } else {
                        recordingDuration = 0
                    }

                    if recentSamples.count < PulseEstimator.minimumSamples ||
                       recordingDuration < PulseEstimator.minimumDuration {

                        qualityToPublish =
                            "Collecting signal — hold fingertip steady"

                    } else {

                        qualityToPublish =
                            "Signal unclear — adjust fingertip"
                    }
                }
            }

            // Send camera and DSP results to SwiftUI.
            let updatedBPM = bpmToPublish
            let updatedQuality = qualityToPublish
            let shouldUpdateDSP = didRunEstimate

            DispatchQueue.main.async { [weak self] in

                guard let self = self else { return }

                self.latestRedMean = sample.redMean
                self.samples = publishedSamples

                if shouldUpdateDSP {

                    self.estimatedBPM = updatedBPM
                    self.signalQualityMessage = updatedQuality
                }
            }
        }

    }

    // MARK: - Status Helper

    private func setStatus(_ message: String) {

        DispatchQueue.main.async {
            self.statusMessage = message
        }
    }
}
