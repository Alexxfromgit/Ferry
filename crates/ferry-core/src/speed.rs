// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
//! Transfer speed and time left, shared by downloads and uploads.

use std::{
    collections::VecDeque,
    time::{Duration, Instant},
};

/// How far back the speed looks. QUIC sends in bursts, and a relay adds its own; averaging
/// over a few seconds keeps the speed and the time left steady while still following a real
/// change within a few seconds.
const WINDOW: Duration = Duration::from_secs(5);

/// Speed over the last [`WINDOW`], and the time left at that speed. The first sample is
/// reported right away, later ones at most every `min_interval` (unless the transfer has
/// finished).
pub(crate) struct SpeedMeter {
    min_interval: Duration,
    /// (time, bytes done), oldest first, covering at least the last [`WINDOW`].
    samples: VecDeque<(Instant, u64)>,
    last_report: Option<Instant>,
}

impl SpeedMeter {
    pub(crate) fn new(start_bytes: u64, min_interval: Duration) -> Self {
        Self::starting_at(start_bytes, min_interval, Instant::now())
    }

    fn starting_at(start_bytes: u64, min_interval: Duration, now: Instant) -> Self {
        Self {
            min_interval,
            samples: VecDeque::from([(now, start_bytes)]),
            last_report: None,
        }
    }

    /// Record that `done` of `total` bytes have been transferred. Returns the speed in bytes
    /// per second and the seconds left, or `None` when it is too early for a new report.
    pub(crate) fn sample(&mut self, done: u64, total: u64) -> Option<(u64, Option<u64>)> {
        self.sample_at(done, total, Instant::now())
    }

    fn sample_at(&mut self, done: u64, total: u64, now: Instant) -> Option<(u64, Option<u64>)> {
        let due = self
            .last_report
            .is_none_or(|at| now.duration_since(at) >= self.min_interval);
        if !due && done < total {
            return None;
        }
        let &(first_at, _) = self.samples.front().expect("never empty");
        if now.duration_since(first_at) < Duration::from_millis(1) {
            return None; // too short to measure a speed
        }
        self.samples.push_back((now, done));
        // Drop samples older than the window, keeping the one that starts it.
        while self.samples.len() > 2 && now.duration_since(self.samples[1].0) >= WINDOW {
            self.samples.pop_front();
        }
        let (from_at, from_bytes) = self.samples[0];
        let elapsed = now.duration_since(from_at).as_secs_f64();
        let mut speed = done.saturating_sub(from_bytes) as f64 / elapsed;
        // Below one byte per second the speed shows as zero; let it reach zero for real.
        if speed < 1.0 {
            speed = 0.0;
        }
        self.last_report = Some(now);
        let eta = (speed >= 1.0).then(|| (total.saturating_sub(done) as f64 / speed).ceil() as u64);
        Some((speed as u64, eta))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const MB: u64 = 1024 * 1024;

    #[test]
    fn never_reports_infinite_speed() {
        let mut meter = SpeedMeter::new(0, Duration::from_millis(250));
        // Completion right away: elapsed is (nearly) zero.
        if let Some((speed, _)) = meter.sample(100, 100) {
            assert!(speed < u64::MAX);
        }
    }

    #[test]
    fn stalled_transfer_has_no_eta() {
        let start = Instant::now();
        let mut meter = SpeedMeter::starting_at(0, Duration::ZERO, start);
        let (speed, eta) = meter
            .sample_at(0, 100, start + Duration::from_millis(5))
            .unwrap();
        assert_eq!(speed, 0);
        assert_eq!(eta, None);
    }

    #[test]
    fn bursts_average_out() {
        // 10 MB/s on average, arriving as 5 MB every half second with nothing in between,
        // sampled every 250 ms.
        let start = Instant::now();
        let mut meter = SpeedMeter::starting_at(0, Duration::from_millis(250), start);
        let total = 200 * MB;
        let mut last = None;
        for tick in 1..=40u64 {
            let done = (tick / 2) * 5 * MB;
            last = meter.sample_at(done, total, start + Duration::from_millis(250 * tick));
            if tick >= 20 {
                let (speed, _) = last.unwrap();
                // Within 15% of the true rate once the window is full, burst or not.
                assert!(
                    (8_900_000..=12_100_000).contains(&speed),
                    "tick {tick}: {speed} B/s"
                );
            }
        }
        // 100 MB left at 10 MB/s.
        let (_, eta) = last.unwrap();
        assert!((9..=11).contains(&eta.unwrap()), "{eta:?}");
    }

    #[test]
    fn follows_a_real_change_within_the_window() {
        let start = Instant::now();
        let mut meter = SpeedMeter::starting_at(0, Duration::ZERO, start);
        let mut done = 0;
        let mut at = start;
        // 10 s at 10 MB/s, then 10 s at 1 MB/s.
        for (rate, seconds) in [(10 * MB, 10), (MB, 10)] {
            for _ in 0..seconds * 4 {
                done += rate / 4;
                at += Duration::from_millis(250);
                meter.sample_at(done, u64::MAX, at);
            }
        }
        let (speed, _) = meter
            .sample_at(done, u64::MAX, at + Duration::from_millis(1))
            .unwrap();
        assert!(
            (MB * 95 / 100..=MB * 12 / 10).contains(&speed),
            "{speed} B/s"
        );
    }

    #[test]
    fn waits_for_the_interval_but_not_for_the_end() {
        let start = Instant::now();
        let mut meter = SpeedMeter::starting_at(0, Duration::from_millis(250), start);
        assert!(
            meter
                .sample_at(10, 100, start + Duration::from_millis(100))
                .is_some()
        );
        assert!(
            meter
                .sample_at(20, 100, start + Duration::from_millis(200))
                .is_none()
        );
        assert!(
            meter
                .sample_at(100, 100, start + Duration::from_millis(210))
                .is_some()
        );
    }
}
