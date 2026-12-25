#!/usr/bin/env python3
"""Reproducible offline analysis for SP25 Pulse camera-derived red-channel CSVs.

The analysis mirrors the documented prototype estimator settings where possible:
15 s rolling windows, 12 s minimum span, 250 samples minimum, timestamp checks,
5% raw-intensity coefficient-of-variation gate, linear detrending, uniform
linear resampling, Hann window, radix-2 FFT, parabolic peak interpolation,
normalised autocorrelation confirmation, and seven-estimate median/MAD output.

This is an offline replay of the algorithm, not a clinical validation.
"""
from __future__ import annotations
import argparse
from pathlib import Path
import math
import re
import json
import numpy as np
import pandas as pd
import matplotlib.pyplot as plt
from scipy.signal import butter, sosfiltfilt, find_peaks

WINDOW_DURATION = 15.0
MINIMUM_DURATION = 12.0
MINIMUM_SAMPLES = 250
MIN_FREQUENCY = 0.75
MAX_FREQUENCY = 3.0
MAX_INTERVAL_S = 0.25
MAX_INTERVAL_RATIO = 1.5
MAX_RAW_CV = 0.05
MIN_SPECTRAL_QUALITY = 4.0
MIN_AUTOCORR = 0.30
MAX_FFT_ACF_DELTA_BPM = 6.0
MEDIAN_HISTORY = 7
MIN_HISTORY_FOR_DISPLAY = 5
MAX_MAD_BPM = 5.0
UPDATE_INTERVAL_S = 0.5


def trial_number(path: Path) -> int | None:
    # Only use the 20 numbered live-test exports. Older pilot CSVs have
    # overlapping trial numbers and are deliberately not mixed into this set.
    m = re.search(
        r'(?:Live[_\s-]*Test[_\s-]*|Test[_\s-]*Live[_\s-]*)(\d{1,2})$',
        path.stem,
        re.I,
    )
    return int(m.group(1)) if m else None


def load_csv(path: Path):
    df = pd.read_csv(path)
    required = {'timestamp_seconds', 'red_mean_intensity'}
    if not required.issubset(df.columns):
        raise ValueError(f'{path.name}: expected columns {sorted(required)}; found {list(df.columns)}')
    df = df[['timestamp_seconds', 'red_mean_intensity']].apply(pd.to_numeric, errors='coerce').dropna()
    df = df[np.isfinite(df.timestamp_seconds) & np.isfinite(df.red_mean_intensity)]
    df = df.sort_values('timestamp_seconds').drop_duplicates('timestamp_seconds', keep='last')
    t = df.timestamp_seconds.to_numpy(float)
    x = df.red_mean_intensity.to_numpy(float)
    if len(x) < 3 or np.any(np.diff(t) <= 0):
        raise ValueError(f'{path.name}: insufficient or invalid timestamps')
    return t, x


def linear_detrend(t: np.ndarray, x: np.ndarray) -> np.ndarray:
    tm = float(np.mean(t)); xm = float(np.mean(x))
    denom = float(np.sum((t - tm) ** 2))
    slope = float(np.sum((t - tm) * (x - xm)) / denom) if denom > 0 else 0.0
    intercept = xm - slope * tm
    return x - (intercept + slope * t)


def autocorrelation_estimate(uniform: np.ndarray, fs: float):
    if len(uniform) <= 4 or not np.isfinite(fs) or fs <= 0:
        return None
    centred = uniform - np.mean(uniform)
    total_energy = float(np.sum(centred * centred))
    if not np.isfinite(total_energy) or total_energy <= 1e-12:
        return None
    min_lag = max(1, int(math.ceil(fs / MAX_FREQUENCY)))
    max_lag = min(len(centred) - 2, int(math.floor(fs / MIN_FREQUENCY)))
    if max_lag <= min_lag + 1:
        return None
    corr = np.zeros(max_lag + 1, dtype=float)
    for lag in range(max_lag + 1):
        corr[lag] = float(np.dot(centred[:len(centred)-lag], centred[lag:])) / total_energy
    best_lag = None
    best_corr = -np.inf
    for lag in range(min_lag + 1, max_lag):
        val = corr[lag]
        if val >= corr[lag - 1] and val > corr[lag + 1] and val > best_corr:
            best_lag = lag
            best_corr = val
    if best_lag is None or best_corr < MIN_AUTOCORR:
        return None
    refined = float(best_lag)
    left, centre, right = corr[best_lag-1], corr[best_lag], corr[best_lag+1]
    denom = left - 2.0 * centre + right
    if abs(denom) > 1e-12:
        offset = 0.5 * (left - right) / denom
        refined += max(-1.0, min(1.0, offset))
    if refined <= 0:
        return None
    bpm = (fs / refined) * 60.0
    if not np.isfinite(bpm) or bpm < MIN_FREQUENCY*60 or bpm > MAX_FREQUENCY*60:
        return None
    return {'bpm': float(bpm), 'corr': float(best_corr), 'lag_samples': float(refined)}


def estimate_window(t: np.ndarray, x: np.ndarray):
    if len(x) < MINIMUM_SAMPLES:
        return None, 'too_few_samples'
    duration = float(t[-1] - t[0])
    if duration < MINIMUM_DURATION or duration <= 0:
        return None, 'short_window'
    intervals = np.diff(t)
    if not np.all(np.isfinite(intervals)) or np.any(intervals <= 0) or np.any(intervals > MAX_INTERVAL_S):
        return None, 'timestamp_interval_limit'
    med_interval = float(np.median(intervals))
    if med_interval <= 0 or np.any(intervals > med_interval * MAX_INTERVAL_RATIO):
        return None, 'timestamp_gap_gate'
    raw_mean = float(np.mean(x))
    raw_cv = float(np.std(x, ddof=0) / max(abs(raw_mean), 1e-9))
    if not np.isfinite(raw_cv) or raw_cv > MAX_RAW_CV:
        return None, 'raw_cv_gate'

    relative_t = t - t[0]
    fs = float((len(x)-1) / duration)
    if not np.isfinite(fs) or fs < 10.0:
        return None, 'sample_rate_gate'

    detrended = linear_detrend(relative_t, x)
    # Linear interpolation to a uniform grid, matching the Swift estimator.
    uniform_t = np.linspace(0.0, duration, len(x))
    uniform = np.interp(uniform_t, relative_t, detrended)
    n = len(uniform)
    hann = 0.5 * (1.0 - np.cos(2.0*np.pi*np.arange(n)/(n-1)))
    windowed = uniform * hann
    signal_energy = float(np.sum(windowed*windowed))
    if not np.isfinite(signal_energy) or signal_energy <= 1e-8:
        return None, 'signal_energy_gate'

    fft_size = 1
    while fft_size < n:
        fft_size <<= 1
    fft_size = max(512, fft_size)
    spectrum = np.fft.rfft(windowed, n=fft_size)
    power = np.abs(spectrum)**2
    bin_width = fs / fft_size
    first_bin = max(1, int(math.ceil(MIN_FREQUENCY/bin_width)))
    last_bin = min(fft_size//2 - 1, int(math.floor(MAX_FREQUENCY/bin_width)))
    if first_bin > last_bin:
        return None, 'empty_frequency_band'
    bins = np.arange(first_bin, last_bin+1)
    powers = power[bins]
    if not len(powers) or not np.all(np.isfinite(powers)):
        return None, 'invalid_spectrum'
    peak_idx = int(np.argmax(powers))
    peak_power = float(powers[peak_idx])
    if not np.isfinite(peak_power) or peak_power <= 0:
        return None, 'no_spectral_peak'
    fractional_bin = float(bins[peak_idx])
    raw_frequency = fractional_bin * bin_width
    edge_guard = 1.25 * bin_width
    if not (raw_frequency > MIN_FREQUENCY + edge_guard and raw_frequency < MAX_FREQUENCY - edge_guard):
        return None, 'band_edge_gate'
    if peak_idx > 0 and peak_idx < len(powers)-1:
        left = math.log(max(float(powers[peak_idx-1]), 1e-12))
        centre = math.log(max(float(powers[peak_idx]), 1e-12))
        right = math.log(max(float(powers[peak_idx+1]), 1e-12))
        denom = left - 2.0*centre + right
        if abs(denom) > 1e-12:
            offset = 0.5*(left-right)/denom
            fractional_bin += max(-1.0, min(1.0, offset))
    median_power = float(np.median(powers))
    quality_score = peak_power / max(median_power, 1e-12)
    if not np.isfinite(quality_score) or quality_score < MIN_SPECTRAL_QUALITY:
        return None, 'spectral_quality_gate'
    frequency = fractional_bin * bin_width
    bpm = frequency * 60.0
    if not np.isfinite(bpm) or bpm < MIN_FREQUENCY*60 or bpm > MAX_FREQUENCY*60:
        return None, 'bpm_range_gate'
    ac = autocorrelation_estimate(uniform, fs)
    if ac is None:
        return None, 'autocorrelation_gate'
    delta = abs(bpm - ac['bpm'])
    if delta > MAX_FFT_ACF_DELTA_BPM:
        return None, 'fft_acf_agreement_gate'
    return {
        'fft_bpm': float(bpm), 'acf_bpm': ac['bpm'], 'fft_acf_delta_bpm': float(delta),
        'acf_peak_correlation': ac['corr'], 'quality_score': float(quality_score),
        'sample_rate_hz': fs, 'raw_cv_percent': raw_cv*100,
        'uniform_t': uniform_t, 'detrended': detrended, 'uniform': uniform,
        'window_t': t.copy(), 'window_x': x.copy(), 'window_duration_s': duration,
    }, 'accepted'


def replay_trial(t: np.ndarray, x: np.ndarray, trial_id: int):
    # Replay at the CameraManager's 0.5-second FFT schedule.
    t0 = float(t[0] + MINIMUM_DURATION)
    eval_times = np.arange(t0, float(t[-1]) + 1e-9, UPDATE_INTERVAL_S)
    rows = []
    history = []
    for now in eval_times:
        mask = (t <= now) & (t >= now - WINDOW_DURATION)
        tw = t[mask]; xw = x[mask]
        if len(tw) == 0:
            continue
        result, reason = estimate_window(tw, xw)
        row = {'trial': trial_id, 'evaluation_time_s': now, 'window_samples': len(tw), 'accepted': result is not None, 'reject_reason': reason}
        if result is None:
            history.clear()  # CameraManager clears history when PulseEstimator returns nil.
            row.update({'fft_bpm': np.nan, 'acf_bpm': np.nan, 'bpm_output': np.nan, 'raw_cv_percent': np.nan})
        else:
            row.update({k: result[k] for k in ['fft_bpm','acf_bpm','fft_acf_delta_bpm','acf_peak_correlation','quality_score','sample_rate_hz','raw_cv_percent']})
            history.append(result['fft_bpm'])
            if len(history) > MEDIAN_HISTORY:
                history = history[-MEDIAN_HISTORY:]
            sorted_bpm = sorted(history)
            middle = len(sorted_bpm)//2
            median_bpm = float(sorted_bpm[middle])
            deviations = sorted(abs(v-median_bpm) for v in sorted_bpm)
            mad = float(deviations[middle])
            row['history_count'] = len(history)
            row['median_bpm'] = median_bpm
            row['mad_bpm'] = mad
            row['bpm_output'] = median_bpm if len(history) >= MIN_HISTORY_FOR_DISPLAY and mad <= MAX_MAD_BPM else np.nan
            row['quality_state'] = 'accepted' if np.isfinite(row['bpm_output']) else 'warming_or_unstable'
        rows.append(row)
    return pd.DataFrame(rows)


def summarize_trial(path: Path, trial_id: int):
    t, x = load_csv(path)
    dt = np.diff(t)
    med_dt = float(np.median(dt))
    gap_count = int(np.sum(dt > med_dt*MAX_INTERVAL_RATIO))
    large_gap_count = int(np.sum(dt > MAX_INTERVAL_S))
    cv = float(np.std(x, ddof=1)/abs(np.mean(x))*100) if abs(np.mean(x)) > 1e-9 else np.nan
    replay = replay_trial(t, x, trial_id)
    accepted = replay[replay['accepted']]
    stable = replay[np.isfinite(replay.get('bpm_output', pd.Series(dtype=float)))]
    stable_bpm = stable['bpm_output'].to_numpy(float) if len(stable) else np.array([])
    return {
        'trial': trial_id, 'source_file': path.name, 'sample_count': len(x),
        'duration_s': float(t[-1]-t[0]), 'median_sample_rate_hz': 1.0/med_dt,
        'mean_sample_rate_hz': float((len(t)-1)/(t[-1]-t[0])),
        'median_interval_ms': med_dt*1000,
        'max_interval_ms': float(np.max(dt)*1000),
        'intervals_over_1p5x_median': gap_count,
        'intervals_over_250ms': large_gap_count,
        'whole_record_cv_percent': cv,
        'accepted_estimator_windows': len(accepted),
        'total_replay_windows': len(replay),
        'accepted_window_percent': 100*len(accepted)/len(replay) if len(replay) else np.nan,
        'stable_display_windows': len(stable),
        'stable_display_percent_of_replay': 100*len(stable)/len(replay) if len(replay) else np.nan,
        'stable_bpm_median': float(np.median(stable_bpm)) if len(stable_bpm) else np.nan,
        'stable_bpm_p10': float(np.percentile(stable_bpm,10)) if len(stable_bpm) else np.nan,
        'stable_bpm_p90': float(np.percentile(stable_bpm,90)) if len(stable_bpm) else np.nan,
        'stable_bpm_mad': float(np.median(np.abs(stable_bpm-np.median(stable_bpm)))) if len(stable_bpm) else np.nan,
        'accepted_fft_median': float(accepted['fft_bpm'].median()) if len(accepted) else np.nan,
        'accepted_acf_median': float(accepted['acf_bpm'].median()) if len(accepted) else np.nan,
        'median_fft_acf_delta': float(accepted['fft_acf_delta_bpm'].median()) if len(accepted) else np.nan,
        'median_acf_peak_correlation': float(accepted['acf_peak_correlation'].median()) if len(accepted) else np.nan,
        'median_spectral_quality': float(accepted['quality_score'].median()) if len(accepted) else np.nan,
    }, replay, t, x


def make_trial_figure(path: Path, trial_id: int, output: Path, outdir: Path):
    t, x = load_csv(path)
    replay = replay_trial(t,x,trial_id)
    # Apply a simple 0.75-3 Hz third-order Butterworth to valid resampled whole signal
    # for display only. Timestamp gaps are excluded from this filtering figure if present.
    dt = np.diff(t); meddt = np.median(dt)
    # For chosen best trials, split continuous segments at >1.5x median gaps.
    split_indices = np.where(dt > meddt*MAX_INTERVAL_RATIO)[0] + 1
    bounds = np.r_[0, split_indices, len(t)]
    longest = max([(a,b) for a,b in zip(bounds[:-1],bounds[1:])], key=lambda ab: ab[1]-ab[0])
    a,b = longest
    tc, xc = t[a:b], x[a:b]
    if len(xc) >= 50:
        fs = 1/np.median(np.diff(tc))
        # Resample on a uniform grid for figure/filtering only.
        tu = np.linspace(tc[0],tc[-1],len(tc))
        xu = np.interp(tu,tc,xc)
        residual = linear_detrend(tu-tu[0],xu)
        sos = butter(3,[MIN_FREQUENCY,MAX_FREQUENCY],btype='bandpass',fs=fs,output='sos')
        filtered = sosfiltfilt(sos,residual)
        # normalized single-sided spectrum
        nfft=max(2048,2**int(np.ceil(np.log2(len(filtered)*4))))
        win=np.hanning(len(filtered))
        spec=np.abs(np.fft.rfft(filtered*win,n=nfft))**2
        freqs=np.fft.rfftfreq(nfft,1/fs)
    else:
        tu, residual, filtered, freqs, spec = tc, xc, xc, np.array([]), np.array([])
    fig, axs = plt.subplots(2,1,figsize=(9,5.3),constrained_layout=True)
    axs[0].plot(tu-tu[0],filtered,lw=0.9)
    axs[0].set_title(f'Trial {trial_id:02d}: band-pass filtered camera intensity')
    axs[0].set_ylabel('Relative intensity (a.u.)'); axs[0].set_xlabel('Time (s)'); axs[0].grid(alpha=.25)
    if len(freqs):
        m=(freqs>=0.5)&(freqs<=3.5)
        axs[1].plot(freqs[m],spec[m],lw=1.0)
        if len(replay):
            valid=replay[replay['accepted']]
            if len(valid):
                med_f=float(valid['fft_bpm'].median()/60)
                axs[1].axvline(med_f,ls='--',lw=1.2,label=f'Rolling FFT median: {med_f*60:.1f} BPM')
                axs[1].legend(frameon=False)
    axs[1].set_title('Dominant-frequency spectrum (longest continuous segment)')
    axs[1].set_xlabel('Frequency (Hz)'); axs[1].set_ylabel('Relative power'); axs[1].grid(alpha=.25)
    fig.suptitle(f'SP25 Pulse — Trial {trial_id:02d} diagnostic',fontsize=13,fontweight='bold')
    fig.savefig(output,dpi=180,bbox_inches='tight'); plt.close(fig)
    return replay


def main():
    p=argparse.ArgumentParser()
    p.add_argument('--raw-dir',type=Path,default=Path('experiments/raw_data'))
    p.add_argument('--out-dir',type=Path,default=Path('results'))
    args=p.parse_args()
    raw_dir=args.raw_dir; out=args.out_dir
    analysis_dir=out/'analysis'; figures_dir=out/'figures'
    analysis_dir.mkdir(parents=True,exist_ok=True); figures_dir.mkdir(parents=True,exist_ok=True)
    candidates=list(raw_dir.glob('*.csv'))
    mapped={}
    for f in candidates:
        n=trial_number(f)
        if n is not None and n not in mapped:
            mapped[n]=f
    if not mapped:
        raise SystemExit(f'No trial CSV files found in {raw_dir}')
    summaries=[]; replays={}; data={}
    for trial_id,path in sorted(mapped.items()):
        summary,replay,t,x=summarize_trial(path,trial_id)
        summaries.append(summary); replays[trial_id]=replay; data[trial_id]=(t,x,path)
    df=pd.DataFrame(summaries).sort_values('trial')
    df.to_csv(analysis_dir/'SP25Pulse_All_Trials_Summary.csv',index=False,float_format='%.4f')
    all_replays=pd.concat([r for r in replays.values() if len(r)],ignore_index=True)
    all_replays.to_csv(analysis_dir/'SP25Pulse_All_Rolling_Windows.csv',index=False,float_format='%.5f')

    # Select four best trials with high usable-window coverage, stable output, low MAD,
    # low FFT/AC disagreement, and no large timestamp gaps. Rank is a transparent
    # engineering screen, not clinical accuracy ranking.
    rank=df.copy()
    rank['score']=(
        rank['stable_display_percent_of_replay'].fillna(0)*0.45 +
        rank['accepted_window_percent'].fillna(0)*0.25 +
        np.maximum(0,10-rank['stable_bpm_mad'].fillna(10))*2.0 +
        np.maximum(0,6-rank['median_fft_acf_delta'].fillna(6))*1.0 -
        rank['intervals_over_1p5x_median'].fillna(0)*3.0 -
        rank['intervals_over_250ms'].fillna(0)*2.0
    )
    rank=rank.sort_values(['score','stable_display_windows'],ascending=False)
    selected=[]
    for _,row in rank.iterrows():
        tid=int(row['trial'])
        if np.isfinite(row['stable_bpm_median']) and row['stable_display_windows']>=5:
            selected.append(tid)
        if len(selected)==4: break
    if selected:
        # One focused diagnostic graph per selected trial.
        for tid in selected:
            path=data[tid][2]
            make_trial_figure(path,tid,figures_dir/f'SP25Pulse_Trial_{tid:02d}_Analysis.png',out)
    selected_df=df[df.trial.isin(selected)].copy()
    selected_df.to_csv(analysis_dir/'SP25Pulse_Best_Four_Summary.csv',index=False,float_format='%.4f')
    (analysis_dir/'selected_trials.json').write_text(json.dumps({'selected_trials':selected,'selection_basis':'highest stable output coverage, accepted window coverage, low median absolute deviation, close FFT/autocorrelation agreement, and timestamp integrity; not clinical accuracy'},indent=2))
    print('ALL TRIALS')
    print(df[['trial','sample_count','duration_s','median_sample_rate_hz','whole_record_cv_percent','intervals_over_1p5x_median','accepted_estimator_windows','total_replay_windows','stable_display_windows','stable_bpm_median','stable_bpm_mad','median_fft_acf_delta','median_acf_peak_correlation']].to_string(index=False))
    print('\nSELECTED:',selected)
    print(f'Outputs: {out.resolve()}')

if __name__=='__main__':
    main()
