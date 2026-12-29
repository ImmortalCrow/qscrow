use std::io::{self, Read, Write};
use std::process::{Command, Stdio};

const SAMPLE_RATE: f32 = 22050.0;
const FRAME_SAMPLES: usize = 512; // ~23.2 ms per frame
const MIN_BPM: f32 = 65.0;
const MAX_BPM: f32 = 185.0;

struct BeatDetector {
    lp_state: f32,
    lp_alpha: f32,
    energy_hist: [f32; 43], // ~1.0s rolling window
    hist_idx: usize,
    hist_len: usize,
    frame_count: u64,
    last_onset_frame: u64,
    intervals: [f32; 12],
    interval_idx: usize,
    interval_len: usize,
    bpm: f32,
    smooth_energy: f32,
}

impl BeatDetector {
    fn new() -> Self {
        // 1-pole low-pass around ~180 Hz to emphasize kick/bass rhythm
        let rc = 1.0 / (2.0 * std::f32::consts::PI * 180.0);
        let dt = 1.0 / SAMPLE_RATE;
        let lp_alpha = dt / (rc + dt);
        Self {
            lp_state: 0.0,
            lp_alpha,
            energy_hist: [0.0; 43],
            hist_idx: 0,
            hist_len: 0,
            frame_count: 0,
            last_onset_frame: 0,
            intervals: [0.5; 12],
            interval_idx: 0,
            interval_len: 0,
            bpm: 120.0,
            smooth_energy: 0.0,
        }
    }

    /// Process one frame of s16le samples. Returns (is_beat, bpm, normalized_energy).
    fn process_frame(&mut self, samples: &[i16]) -> (bool, f32, f32) {
        self.frame_count += 1;
        let mut bass_sq_sum = 0.0f32;
        let mut full_sq_sum = 0.0f32;
        for &s in samples {
            let x = s as f32 / 32768.0;
            full_sq_sum += x * x;
            self.lp_state += self.lp_alpha * (x - self.lp_state);
            bass_sq_sum += self.lp_state * self.lp_state;
        }
        let n = samples.len().max(1) as f32;
        let bass_energy = (bass_sq_sum / n).sqrt();
        let full_rms = (full_sq_sum / n).sqrt();

        // Smooth normalized energy [0..1]
        let norm_e = (full_rms * 3.8).min(1.0);
        self.smooth_energy = self.smooth_energy * 0.72 + norm_e * 0.28;

        let mean = if self.hist_len > 0 {
            let sum: f32 = self.energy_hist[..self.hist_len].iter().sum();
            sum / self.hist_len as f32
        } else {
            0.0
        };

        self.energy_hist[self.hist_idx] = bass_energy;
        self.hist_idx = (self.hist_idx + 1) % self.energy_hist.len();
        if self.hist_len < self.energy_hist.len() {
            self.hist_len += 1;
        }

        // Minimum refractory period (~260ms = ~230 BPM ceiling)
        let min_gap_frames = ((0.26 * SAMPLE_RATE) / FRAME_SAMPLES as f32) as u64;
        let gap = self.frame_count.saturating_sub(self.last_onset_frame);
        let is_beat = self.hist_len >= 8
            && bass_energy > 0.012
            && bass_energy > mean * 1.42
            && gap >= min_gap_frames;

        if is_beat {
            if self.last_onset_frame > 0 {
                let dt_sec = (gap as f32 * FRAME_SAMPLES as f32) / SAMPLE_RATE;
                if dt_sec >= 0.25 && dt_sec <= 1.8 {
                    let mut inst_bpm = 60.0 / dt_sec;
                    while inst_bpm < MIN_BPM {
                        inst_bpm *= 2.0;
                    }
                    while inst_bpm > MAX_BPM {
                        inst_bpm *= 0.5;
                    }
                    self.intervals[self.interval_idx] = inst_bpm;
                    self.interval_idx = (self.interval_idx + 1) % self.intervals.len();
                    if self.interval_len < self.intervals.len() {
                        self.interval_len += 1;
                    }
                    // Median of recent onset BPMs rejects outliers cleanly
                    let mut sorted = [0.0f32; 12];
                    let len = self.interval_len;
                    sorted[..len].copy_from_slice(&self.intervals[..len]);
                    sorted[..len].sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
                    let median = sorted[len / 2];
                    self.bpm = self.bpm * 0.72 + median * 0.28;
                }
            }
            self.last_onset_frame = self.frame_count;
        }

        (is_beat, self.bpm, self.smooth_energy)
    }
}

fn spawn_audio_capture() -> Option<std::process::Child> {
    // Prefer parec on @DEFAULT_MONITOR@ (works on both PipeWire-Pulse & PulseAudio)
    if let Ok(child) = Command::new("parec")
        .args([
            "--format=s16le",
            "--rate=22050",
            "--channels=1",
            "--latency-msec=40",
            "-d",
            "@DEFAULT_MONITOR@",
        ])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
    {
        return Some(child);
    }
    // Fallback to pw-cat raw monitor stream
    Command::new("pw-cat")
        .args([
            "--record",
            "--raw",
            "--format=s16",
            "--rate=22050",
            "--channels=1",
            "-",
        ])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()
}

pub fn run(_args: &[String]) -> i32 {
    let mut child = match spawn_audio_capture() {
        Some(c) => c,
        None => {
            eprintln!("beat-tracker: neither parec nor pw-cat available");
            return 1;
        }
    };
    let mut stdout_stream = match child.stdout.take() {
        Some(s) => s,
        None => return 1,
    };

    let mut detector = BeatDetector::new();
    let mut raw_buf = [0u8; FRAME_SAMPLES * 2];
    let mut samples = [0i16; FRAME_SAMPLES];
    let mut out = io::stdout().lock();
    let mut since_emit: u32 = 0;

    loop {
        if stdout_stream.read_exact(&mut raw_buf).is_err() {
            break;
        }
        for i in 0..FRAME_SAMPLES {
            samples[i] = i16::from_le_bytes([raw_buf[i * 2], raw_buf[i * 2 + 1]]);
        }
        let (is_beat, bpm, energy) = detector.process_frame(&samples);
        since_emit += 1;
        // Emit immediately on detected beat or every ~200ms (~9 frames)
        if is_beat || since_emit >= 9 {
            since_emit = 0;
            if writeln!(
                out,
                "{{\"bpm\":{:.1},\"beat\":{},\"energy\":{:.3}}}",
                bpm,
                if is_beat { "true" } else { "false" },
                energy
            )
            .is_err()
            {
                break;
            }
            let _ = out.flush();
        }
    }

    let _ = child.kill();
    let _ = child.wait();
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_synthetic_128_bpm_kick_train() {
        let mut det = BeatDetector::new();
        let target_bpm = 128.0f32;
        let beat_period_samples = (SAMPLE_RATE * 60.0 / target_bpm) as usize;
        let total_samples = (SAMPLE_RATE * 6.0) as usize; // 6 seconds
        let mut signal = vec![0i16; total_samples];
        for i in 0..total_samples {
            let phase = i % beat_period_samples;
            if phase < 900 {
                // 90 Hz decaying kick impulse
                let env = (-(phase as f32) / 300.0).exp();
                let s = (2.0 * std::f32::consts::PI * 90.0 * phase as f32 / SAMPLE_RATE).sin();
                signal[i] = (s * env * 24000.0) as i16;
            }
        }
        let mut beats = 0;
        let mut last_bpm = 120.0;
        for chunk in signal.chunks_exact(FRAME_SAMPLES) {
            let (b, bpm, _) = det.process_frame(chunk);
            if b {
                beats += 1;
            }
            last_bpm = bpm;
        }
        assert!(beats >= 8, "expected >=8 beats, got {}", beats);
        assert!(
            (last_bpm - target_bpm).abs() < 10.0,
            "expected ~{} BPM, got {}",
            target_bpm,
            last_bpm
        );
    }
}
