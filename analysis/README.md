# Offline PPG analysis

This folder contains the Python script used to screen the 20 SP25 Pulse live-test CSV recordings and generate the analysis tables and four selected trial figures.

## Input files

Place the exported camera CSV files in `experiments/raw_data/` at the repository root. Each file must contain:

- `timestamp_seconds`
- `red_mean_intensity`

The script recognises filenames such as `SP25Pulse_Live_Test_01.csv` through `SP25Pulse_Live_Test_20.csv`. It also recognises `SP25Pulse_Test_Live_11.csv` and a space before a trial number, as in the original Trial 09 filename.

Raw recordings are intentionally excluded from GitHub by `.gitignore`. Do not commit personal measurement recordings.

## Run on macOS

From the repository root:

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r analysis/requirements.txt
python analysis/analyze_sp25pulse.py --raw-dir experiments/raw_data --out-dir results
```

The script writes the all-trial summary, rolling-window results, best-four summary, and one diagnostic figure for each selected trial.

## Processing used for the offline replay

The replay follows the prototype settings: 15-second windows, 12-second minimum duration, at least 250 samples, timestamp-gap checks, a 5% raw-intensity variation gate, linear detrending, uniform linear resampling, a Hann window, radix-2 FFT with parabolic peak interpolation, autocorrelation confirmation, and a seven-estimate median with a MAD stability check.

The Butterworth band-pass filter in the individual trial figures is for offline visual inspection. The displayed frequency estimate is obtained from the rolling FFT replay. The outputs are engineering diagnostics, not a clinical validation or a reference-device comparison.
