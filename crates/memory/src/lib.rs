//! A lossless task history lives in SQLite. This expendable projection is
//! only the context for the next turn. It never contains capabilities.
#![forbid(unsafe_code)]
pub mod facts;
use serde::{Deserialize, Serialize};

const RECENT_PAIRS: usize = 3;
const RECENT_BYTES: usize = 6000;
const EXCERPTS: usize = 4;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Exchange {
    pub task: u32,
    pub user: String,
    pub assistant: String,
}

fn excerpt(s: &str, limit: usize) -> String {
    if s.chars().count() <= limit {
        return s.to_owned();
    }
    let head: String = s.chars().take(limit * 2 / 3).collect();
    let tail: String = s
        .chars()
        .rev()
        .take(limit / 3)
        .collect::<Vec<_>>()
        .into_iter()
        .rev()
        .collect();
    format!("{head} […] {tail}")
}

/// A hard character budget for a view that must retain both ends of a
/// long observation. The immutable source is never rewritten.
pub fn bounded_excerpt(text: &str, limit: usize) -> String {
    if text.chars().count() <= limit {
        return text.to_owned();
    }
    if limit < 8 {
        return text.chars().take(limit).collect();
    }
    excerpt(text, limit - " […] ".chars().count())
}

impl Exchange {
    pub fn abbreviated(&self) -> Self {
        Self {
            task: self.task,
            user: excerpt(&self.user, 96),
            assistant: excerpt(&self.assistant, 128),
        }
    }
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct Memory {
    pub compacted: u32,
    pub excerpts: Vec<Exchange>,
    pub recent: Vec<Exchange>,
}

impl Memory {
    pub fn consistent(&self, session: u32, accepted: u32, compacted: u32) -> bool {
        let mut exchanges = self.excerpts.iter().chain(&self.recent).peekable();
        self.compacted == compacted
            && self.recent.len() <= RECENT_PAIRS
            && self.excerpts.len() == (compacted as usize).min(EXCERPTS)
            && compacted.checked_add(self.recent.len() as u32) == Some(accepted)
            && exchanges.peek().is_some_and(|pair| pair.task == session)
            && exchanges.is_sorted_by(|a, b| a.task < b.task)
    }

    pub fn count(&self) -> u32 {
        self.compacted + self.recent.len() as u32
    }

    /// Deterministic first pass, independent of any model or network. Keep
    /// both sides of a turn together, retaining the original request and the
    /// most recent excerpts. Rebuilding this projection costs no model calls.
    pub fn append(&mut self, pair: Exchange) {
        self.recent.push(pair);
        while self.recent.len() > RECENT_PAIRS
            || self
                .recent
                .iter()
                .map(|p| p.user.len() + p.assistant.len())
                .sum::<usize>()
                > RECENT_BYTES
        {
            self.fold_oldest();
        }
    }

    pub fn fold_oldest(&mut self) -> bool {
        if self.recent.is_empty() {
            return false;
        }
        let pair = self.recent.remove(0);
        self.excerpts.push(pair.abbreviated());
        if self.excerpts.len() > EXCERPTS {
            self.excerpts.remove(1);
        }
        self.compacted += 1;
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pair(i: u32) -> Exchange {
        Exchange {
            task: i,
            user: format!("u{i}"),
            assistant: format!("a{i}"),
        }
    }

    #[test]
    fn stores_bounded_pairs_and_retains_the_first_goal() {
        let mut m = Memory::default();
        for id in 1..=15 {
            m.append(pair(id));
        }
        assert_eq!(m.count(), 15);
        assert_eq!(m.compacted, 12);
        assert_eq!(m.recent, [pair(13), pair(14), pair(15)]);
        assert_eq!(m.excerpts, [pair(1), pair(10), pair(11), pair(12)]);
        let saved = serde_json::to_vec(&m).unwrap();
        assert_eq!(serde_json::from_slice::<Memory>(&saved).unwrap(), m);
    }

    #[test]
    fn large_unicode_turns_become_explicit_excerpts_without_splitting_a_pair() {
        let mut m = Memory::default();
        let mut large = pair(1);
        large.assistant = format!("开始{}结束", "🙂".repeat(2000));
        m.append(large.clone());
        m.append(pair(2));
        assert_eq!(m.recent, [pair(2)]);
        assert_eq!(m.excerpts[0].user, large.user);
        assert!(m.excerpts[0].assistant.contains("[…]"));
        assert!(m.excerpts[0].assistant.ends_with("结束"));
        assert!(large.assistant.chars().count() > 2000);
    }
}
