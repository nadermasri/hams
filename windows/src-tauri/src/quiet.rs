//! Notices a forgotten recording: hardly any words for a while. It counts words instead of waiting
//! for total silence, because a forgotten recording still catches a stray word now and then.

/// Fewer words per minute than this isn't a conversation.
const WORDS_PER_MINUTE: usize = 2;
/// This many words while Hams is asking means people are talking again.
const WORDS_TO_CONTINUE: usize = 8;
/// How long Hams waits for an answer before it stops.
const SECONDS_TO_ANSWER: f64 = 60.0;

#[derive(Debug, PartialEq)]
pub enum Action { None, Ask, Dismiss, Stop }

/// All times are seconds since the recording started.
#[derive(Default)]
pub struct Watch { heard: Vec<(f64, usize)>, active_at: f64, asked_at: Option<f64> }

impl Watch {
    pub fn heard(&mut self, now: f64, text: &str) { self.heard.push((now, text.split_whitespace().count())); }

    /// Someone is still there: start counting quiet time again.
    pub fn keep(&mut self, now: f64) -> Action {
        self.active_at = now;
        if self.asked_at.take().is_some() { Action::Dismiss } else { Action::None }
    }

    pub fn asking(&self) -> bool { self.asked_at.is_some() }

    fn words_after(&self, t: f64) -> usize { self.heard.iter().rev().take_while(|h| h.0 > t).map(|h| h.1).sum() }

    pub fn check(&mut self, now: f64, minutes: u32) -> Action {
        if minutes == 0 { return self.keep(now); }
        if let Some(asked) = self.asked_at {
            if self.words_after(asked) >= WORDS_TO_CONTINUE { return self.keep(now); }
            return if now - asked >= SECONDS_TO_ANSWER { Action::Stop } else { Action::None };
        }
        let window = minutes as f64 * 60.0;
        if now - self.active_at >= window && self.words_after(now - window) < WORDS_PER_MINUTE * minutes as usize {
            self.asked_at = Some(now);
            return Action::Ask;
        }
        Action::None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Runs `check` every 5 s and returns the first time it does something.
    fn run(w: &mut Watch, from: f64, to: f64, minutes: u32) -> Option<(f64, Action)> {
        let mut t = from;
        while t <= to {
            let a = w.check(t, minutes);
            if a != Action::None { return Some((t, a)); }
            t += 5.0;
        }
        None
    }

    #[test]
    fn asks_then_stops_when_nobody_talks() {
        let mut w = Watch::default();
        assert_eq!(run(&mut w, 0.0, 9999.0, 15), Some((900.0, Action::Ask)));
        assert_eq!(run(&mut w, 905.0, 9999.0, 15), Some((960.0, Action::Stop)));
    }

    #[test]
    fn stray_words_dont_keep_it_going() {
        let mut w = Watch::default();
        for i in 0..7 {
            let t = i as f64 * 120.0;
            w.heard(t, "oh okay");
            assert_eq!(run(&mut w, t, t + 115.0, 15), None);
        }
        assert_eq!(run(&mut w, 840.0, 9999.0, 15), Some((900.0, Action::Ask)));
    }

    #[test]
    fn conversation_keeps_it_going() {
        let mut w = Watch::default();
        for i in 0..=720 {
            w.heard(i as f64 * 5.0, "so the next step here");
            assert_eq!(w.check(i as f64 * 5.0, 15), Action::None);
        }
    }

    #[test]
    fn talking_or_answering_cancels_the_question() {
        let mut w = Watch::default();
        run(&mut w, 0.0, 900.0, 15);
        w.heard(920.0, "sorry we are back let us continue now");
        assert_eq!(w.check(925.0, 15), Action::Dismiss);
        assert_eq!(run(&mut w, 930.0, 9999.0, 15), Some((1825.0, Action::Ask)));
        assert_eq!(w.keep(1830.0), Action::Dismiss);
        assert_eq!(run(&mut w, 1835.0, 2725.0, 15), None);
    }

    #[test]
    fn never_means_never() { assert_eq!(run(&mut Watch::default(), 0.0, 99999.0, 0), None); }
}
