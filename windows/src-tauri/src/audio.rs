//! Captures the microphone ("Me") and, on Windows, everything the PC plays ("Them": Zoom, Teams,
//! Meet...) through WASAPI loopback. Both are turned into 16 kHz mono for Whisper.
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::{Arc, Mutex};

pub const RATE: u32 = 16_000;

/// Audio from one source, waiting to be transcribed.
#[derive(Default)]
pub struct Source {
    pub samples: Mutex<Vec<f32>>,
    /// Latest loudness 0…1 (stored as f32 bits) for the level meter.
    pub level: AtomicU32,
}

impl Source {
    pub fn level(&self) -> f32 { f32::from_bits(self.level.load(Ordering::Relaxed)) }
}

pub struct Capture { pub mic: Arc<Source>, pub call: Arc<Source>, stop: Arc<AtomicBool>, thread: Option<std::thread::JoinHandle<()>> }

impl Capture {
    /// Starts capturing on a background thread (audio streams can't move between threads).
    pub fn start(mic: bool, call: bool) -> Result<Capture, String> {
        let (mic_src, call_src) = (Arc::new(Source::default()), Arc::new(Source::default()));
        let stop = Arc::new(AtomicBool::new(false));
        let (tx, rx) = std::sync::mpsc::channel::<Result<(), String>>();
        let (m, c, s) = (mic_src.clone(), call_src.clone(), stop.clone());
        let thread = std::thread::spawn(move || {
            let host = cpal::default_host();
            let mut streams = Vec::new();
            let mut errors = Vec::new();
            if mic {
                match host.default_input_device().ok_or("No microphone found.".to_string())
                    .and_then(|d| open(&d, true, m.clone())) {
                    Ok(st) => streams.push(st),
                    Err(e) => errors.push(format!("Microphone: {e}")),
                }
            }
            if call {
                // On Windows, opening the speakers as an input records what they play (loopback).
                match host.default_output_device().ok_or("No speakers found.".to_string())
                    .and_then(|d| open(&d, false, c.clone())) {
                    Ok(st) => streams.push(st),
                    Err(e) => errors.push(format!("Call audio: {e}")),
                }
            }
            if streams.is_empty() {
                let _ = tx.send(Err(if errors.is_empty() { "Nothing to record: turn on the microphone or call audio.".into() } else { errors.join(" ") }));
                return;
            }
            let _ = tx.send(Ok(()));
            while !s.load(Ordering::Relaxed) { std::thread::sleep(std::time::Duration::from_millis(50)); }
            drop(streams);
        });
        rx.recv().map_err(|e| e.to_string())??;
        Ok(Capture { mic: mic_src, call: call_src, stop, thread: Some(thread) })
    }

    pub fn stop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
        if let Some(t) = self.thread.take() { let _ = t.join(); }
    }
}

impl Drop for Capture { fn drop(&mut self) { self.stop(); } }

fn open(device: &cpal::Device, input: bool, out: Arc<Source>) -> Result<cpal::Stream, String> {
    let config = if input { device.default_input_config() } else { device.default_output_config() }
        .map_err(|e| e.to_string())?;
    let (channels, rate) = (config.channels() as usize, config.sample_rate() as u32);
    let mut resampler = Resampler::new(rate);
    let err = |e: cpal::Error| eprintln!("audio stream error: {e}");
    macro_rules! build {
        ($t:ty) => {
            device.build_input_stream(config.clone().into(), move |data: &[$t], _: &_| {
                let mono: Vec<f32> = data.chunks(channels)
                    .map(|f| f.iter().map(|&x| <f32 as cpal::FromSample<$t>>::from_sample_(x)).sum::<f32>() / channels as f32)
                    .collect();
                let rms = (mono.iter().map(|x| x * x).sum::<f32>() / mono.len().max(1) as f32).sqrt();
                out.level.store((rms * 8.0).min(1.0).to_bits(), Ordering::Relaxed);
                let resampled = resampler.push(&mono);
                if let Ok(mut buf) = out.samples.lock() { buf.extend_from_slice(&resampled); }
            }, err, None)
        };
    }
    let stream = match config.sample_format() {
        cpal::SampleFormat::F32 => build!(f32),
        cpal::SampleFormat::I16 => build!(i16),
        cpal::SampleFormat::I32 => build!(i32),
        cpal::SampleFormat::U16 => build!(u16),
        f => return Err(format!("unsupported sample format {f}")),
    }.map_err(|e| e.to_string())?;
    stream.play().map_err(|e| e.to_string())?;
    Ok(stream)
}

/// Simple linear resampler to 16 kHz, good enough for speech.
struct Resampler { step: f64, pos: f64, last: f32 }

impl Resampler {
    fn new(from: u32) -> Self { Resampler { step: from as f64 / RATE as f64, pos: 0.0, last: 0.0 } }
    fn push(&mut self, input: &[f32]) -> Vec<f32> {
        let mut out = Vec::with_capacity((input.len() as f64 / self.step) as usize + 1);
        while self.pos < input.len() as f64 {
            let i = self.pos.floor() as isize;
            let frac = (self.pos - i as f64) as f32;
            let a = if i - 1 < 0 { self.last } else { input[(i - 1) as usize] };
            let b = input[i as usize];
            out.push(a + (b - a) * frac);
            self.pos += self.step;
        }
        self.pos -= input.len() as f64;
        self.last = *input.last().unwrap_or(&self.last);
        out
    }
}
