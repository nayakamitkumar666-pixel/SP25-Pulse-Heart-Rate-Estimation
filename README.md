# SP25 Pulse — Camera-Based Heart-Rate Estimation Using Smartphone PPG

**Course:** EE4999 — Signal Processing Project  
**Student:** Amit Kumar Nayak  
**Roll number:** 25F2100131  
**Project type:** Individual  
**Application:** SP25 Pulse (iOS)

## Project

SP25 Pulse is an iOS prototype that captures fingertip video using the rear camera and flashlight of an iPhone. It calculates the mean red-channel intensity of each camera frame, builds a time-stamped signal, and estimates a pulse rate using basic digital signal-processing methods.

The application displays the camera-derived waveform and an estimated BPM when the signal passes the prototype checks. It can also export the raw timestamp and red-intensity samples to CSV.

This is an educational signal-processing prototype. It is not a medical device and its BPM output has not been validated for clinical use.

## Video demonstration

[Watch the SP25 Pulse project demonstration](https://drive.google.com/file/d/1GvxR3_MtZTFeRL-aJnke8NtEy2NoAkt_/view)

The video demonstrates the iPhone 16 application, fingertip placement, camera and flashlight operation, live PPG waveform, BPM display, signal-quality behaviour, and CSV export. If Google Drive requests access, set the file's general access to **Anyone with the link — Viewer**.

## Repository layout

```text
SP25-Pulse-Heart-Rate-Estimation/
├── SP25Pulse/                 # Xcode project and Swift source
├── analysis/                  # Reproducible Python analysis
├── results/
│   ├── analysis/              # Trial summaries and rolling-window outputs
│   └── figures/               # Four selected trial graphs
├── docs/
│   ├── screenshots/          # Representative app screenshots
│   ├── Final_Report.docx
│   └── Final_Report.pdf
└── experiments/raw_data/     # Local CSV input; excluded from GitHub
```

## Build the iOS application

1. Install Xcode 26.6 or a compatible newer version on a Mac.
2. Clone this repository and open `SP25Pulse/SP25Pulse.xcodeproj`.
3. Select the `SP25Pulse` app target.
4. Under **Signing & Capabilities**, enable automatic signing and select your own Apple development team. Change the bundle identifier if Xcode reports that it is already in use.
5. Connect an iPhone, select it as the run destination, and press **Run**.
6. Allow camera access when prompted. Start a measurement and place a fingertip steadily over the rear camera and flashlight.

Actual camera/flashlight acquisition requires a physical iPhone. The iOS Simulator can be used for interface/build checks but not for this camera PPG measurement.

## Run the Python analysis

Keep the exported CSVs locally in `experiments/raw_data/`. Then run:

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r analysis/requirements.txt
python analysis/analyze_sp25pulse.py --raw-dir experiments/raw_data --out-dir results
```

The analysis script screens the 20 numbered live-test recordings, evaluates rolling windows, and selects the four strongest recordings using window acceptance, stable output coverage, median absolute deviation, FFT/autocorrelation agreement, and timestamp integrity. It recreates the summary tables and selected figures.

## Data and privacy

Raw camera measurements are not committed to this repository. The `.gitignore` file excludes `experiments/raw_data/`. The analysis script and derived summaries/figures are included so the processing and reported results can be reviewed. To reproduce the analysis from scratch, provide the original CSV files locally.

## Main signal-processing steps

- Mean red-channel intensity extraction from each frame.
- Timestamp validation and linear resampling to a uniform grid.
- Linear detrending to reduce baseline drift.
- Hann windowing before FFT analysis.
- Dominant-frequency selection in the 0.75–3.0 Hz search band (45–180 BPM).
- Parabolic peak interpolation and autocorrelation confirmation.
- Rolling median and median-absolute-deviation checks before displaying BPM.

## Report

The final project report is available in `docs/Final_Report.pdf` and `docs/Final_Report.docx`.

## GitHub release steps

See [`docs/GitHub_Push_Guide.md`](docs/GitHub_Push_Guide.md) for the commands to add the latest local Xcode source, analysis outputs and report to the existing repository and push the final commit.
