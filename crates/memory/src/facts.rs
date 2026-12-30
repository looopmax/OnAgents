//! On-device helpers for private notes. No model calls, identities or storage.
//! Suggestions never write a fact. The journal checks source and owner again
//! on confirmation and when material is explicitly selected for one reply.

use std::collections::BTreeSet;

pub const MAX_FACTS: usize = 24;
pub const MAX_TEXT: usize = 240;
pub const MAX_LABEL: usize = 32;
pub const MAX_SELECTED: usize = 3;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Category {
    Preference,
    Decision,
    Todo,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Suggestion {
    pub category: Category,
    pub label: &'static str,
    pub text: String,
}

fn has(text: &str, phrases: &[&str]) -> bool {
    phrases.iter().any(|phrase| text.contains(phrase))
}

/// Keep the user's wording. A heuristic classifies an explicit statement,
/// never rewrites it, guesses a personal attribute or parses tool data.
pub fn suggest(body: &str) -> Option<Suggestion> {
    for line in body.split(['\n', '。', '！', '!']) {
        let line = line.trim();
        if line.is_empty()
            || line.chars().count() > MAX_TEXT
            || line.chars().any(char::is_control)
            || has(
                line,
                &[
                    "?",
                    "？",
                    "如果",
                    "假如",
                    "例如",
                    "比如",
                    "请勿记",
                    "不要记",
                ],
            )
        {
            continue;
        }
        let normalized = line.to_lowercase();
        let starts = |phrases: &[&str]| phrases.iter().any(|p| normalized.starts_with(p));
        let (category, label) = if starts(&[
            "我喜欢",
            "我不喜欢",
            "我偏好",
            "我更喜欢",
            "我的偏好",
            "我习惯",
            "我希望以后",
            "以后请",
            "偏好",
            "i prefer ",
            "please always ",
        ]) {
            let label = if has(
                &normalized,
                &["中文", "英文", "英语", "汉语", "语言", "english", "chinese"],
            ) {
                "回复语言"
            } else if has(
                &normalized,
                &[
                    "简短", "简洁", "详细", "要点", "列表", "表格", "格式", "bullet", "concise",
                ],
            ) {
                "回复方式"
            } else {
                "个人偏好"
            };
            (Category::Preference, label)
        } else if starts(&[
            "决定",
            "我决定",
            "我们决定",
            "已经确定",
            "确认采用",
            "结论",
            "decision:",
            "we decided ",
        ]) {
            (Category::Decision, "已定事项")
        } else if starts(&[
            "待办",
            "还需要",
            "接下来要",
            "下一步",
            "请提醒我",
            "记得",
            "todo:",
            "to do:",
        ]) {
            (Category::Todo, "待办事项")
        } else {
            continue;
        };
        return Some(Suggestion {
            category,
            label,
            text: line.to_string(),
        });
    }
    None
}

pub fn normalized_label(label: &str) -> String {
    label
        .chars()
        .filter(|c| !c.is_whitespace())
        .flat_map(char::to_lowercase)
        .collect()
}

pub fn valid_text(text: &str, max: usize) -> bool {
    !text.is_empty()
        && text == text.trim()
        && text.chars().count() <= max
        && !text.chars().any(|c| {
            c.is_control() || matches!(c, '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}')
        })
}

// A deliberately small bilingual glossary. Matches are candidates, never
// evidence that two statements have the same meaning or grant access.
const TOPICS: &[&[&str]] = &[
    &[
        "偏好",
        "喜欢",
        "习惯",
        "倾向",
        "prefer",
        "favourite",
        "favorite",
    ],
    &["开会", "会议", "例会", "碰头", "会面", "meeting", "standup"],
    &[
        "交付",
        "截止",
        "到期",
        "期限",
        "最后日期",
        "deadline",
        "due date",
    ],
    &["上线", "发布", "发版", "发行", "release", "launch"],
    &[
        "简短",
        "精简",
        "简明",
        "简洁",
        "简要",
        "简练",
        "短一点",
        "concise",
        "brief",
    ],
    &[
        "时间",
        "何时",
        "几点",
        "日期",
        "哪天",
        "什么时候",
        "when",
        "time",
        "date",
    ],
    &[
        "地点", "地址", "位置", "哪里", "在哪", "哪儿", "where", "location", "address",
    ],
    &[
        "待办",
        "未完成",
        "下一步",
        "还需要",
        "要做",
        "todo",
        "to do",
    ],
    &[
        "决定",
        "确定",
        "结论",
        "定案",
        "决定了",
        "拍板",
        "decision",
        "decided",
    ],
    &["预算", "费用", "成本", "花费", "多少钱", "cost", "budget"],
    &["名字", "称呼", "怎么叫", "叫我", "name"],
    &[
        "语言", "英文", "英语", "中文", "汉语", "language", "english", "chinese",
    ],
];

fn grams(text: &str) -> BTreeSet<(char, char)> {
    text.chars()
        .zip(text.chars().skip(1))
        .filter(|(a, b)| a.is_alphanumeric() && b.is_alphanumeric())
        .collect()
}

fn topics(text: &str) -> u32 {
    TOPICS.iter().enumerate().fold(0, |mask, (i, topic)| {
        if topic.iter().any(|term| {
            if !term.is_ascii() {
                return text.contains(term);
            }
            text.match_indices(term).any(|(start, _)| {
                let word = |c: char| c.is_ascii_alphanumeric() || c == '_';
                !text[..start].chars().next_back().is_some_and(word)
                    && !text[start + term.len()..].chars().next().is_some_and(word)
            })
        }) {
            mask | (1 << i)
        } else {
            mask
        }
    })
}

/// Callers must apply owner and thread visibility *before* ranking. Return
/// zero for unrelated material, and prefer literal matches over topic overlap.
pub struct Query {
    raw: String,
    pairs: BTreeSet<(char, char)>,
    topics: u32,
}

impl Query {
    pub fn new(query: &str) -> Self {
        let raw = query.trim().to_lowercase();
        Self {
            pairs: grams(&raw),
            topics: topics(&raw),
            raw,
        }
    }

    pub fn score(&self, body: &str) -> u32 {
        self.find(body, true).0
    }

    /// Score and approximate character offset for the excerpt. Only retain
    /// pairs present in the small query, never build a full response index.
    pub fn find(&self, body: &str, allow_related: bool) -> (u32, usize) {
        if self.raw.is_empty() {
            return (0, 0);
        }
        let target = body.to_lowercase();
        if let Some(start) = target.find(&self.raw) {
            return (1000, target[..start].chars().count());
        }
        if !allow_related {
            return (0, 0);
        }
        let overlap = if self.topics == 0 {
            0
        } else {
            topics(&target) & self.topics
        };
        let mut first = None;
        if overlap != 0 {
            first = TOPICS
                .iter()
                .enumerate()
                .filter(|(i, _)| overlap & (1 << i) != 0)
                .flat_map(|(_, words)| words.iter().filter_map(|word| target.find(word)))
                .min()
                .map(|i| target[..i].chars().count());
        }
        let mut shared = BTreeSet::new();
        for (i, pair) in target.chars().zip(target.chars().skip(1)).enumerate() {
            if self.pairs.contains(&pair) {
                first.get_or_insert(i);
                shared.insert(pair);
            }
        }
        // A lone two-character overlap (especially an English bigram)
        // is weak evidence when no known topic matched.
        if overlap == 0 && shared.len() < 2.max(self.pairs.len().div_ceil(2)) {
            return (0, 0);
        }
        (
            overlap.count_ones() * 30 + shared.len().min(64) as u32,
            first.unwrap_or_default(),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn suggestions_are_literal_and_skip_questions_examples_and_overlong_sentences() {
        for (text, category, title) in [
            ("我喜欢简洁的要点", Category::Preference, "回复方式"),
            ("以后请使用中文", Category::Preference, "回复语言"),
            ("我们决定十号上线", Category::Decision, "已定事项"),
            ("待办 清点设备", Category::Todo, "待办事项"),
            ("I prefer English", Category::Preference, "回复语言"),
        ] {
            assert_eq!(
                suggest(&format!("你好。\n {text}！另起一段")).unwrap(),
                Suggestion {
                    category,
                    label: title,
                    text: text.into()
                }
            );
        }
        for text in [
            "我喜欢什么？",
            "如果我喜欢唱歌",
            "不要记住我喜欢什么",
            "例如我决定明天发布",
            "我喜欢\t隐藏换行",
            "明天开会",
        ] {
            assert!(suggest(text).is_none());
        }
        assert!(suggest(&format!("我喜欢{}", "字".repeat(MAX_TEXT))).is_none());
    }

    #[test]
    fn bounded_unicode_and_normalized_labels() {
        assert!(valid_text(&"猫".repeat(MAX_TEXT), MAX_TEXT));
        for text in ["", " ", " 中间", "不能\n换行", "错\u{202e}向"] {
            assert!(!valid_text(text, MAX_TEXT));
        }
        assert_eq!(normalized_label(" Foo  BAR "), normalized_label("foobar"));
    }

    #[test]
    fn lexical_recognition_has_predictable_limits() {
        let query = Query::new("哪天发版");
        let related = query.score("周五发布");
        assert!(related > 0);
        assert!(query.score("时间确定，周五上线") > related);
        assert!(query.score("哪天发版由你决定") > query.score("时间确定，周五上线"));
        assert_eq!(query.score("我喜欢吃苹果"), 0);
        assert!(Query::new("费用").score("the budget is approved") > 0);
        assert_eq!(Query::new("  ").score("任何文字"), 0);
        assert_eq!(Query::new("哪天").score("update filename"), 0);
        assert_eq!(Query::new("需求说明").score("明天有需求"), 0);
        assert_eq!(Query::new("上线").find("🔎release tomorrow", true), (30, 1));
        assert_eq!(Query::new("成本").find("budget", false), (0, 0));
        assert_eq!(Query::new("BUDGET").find("新 budget", false), (1000, 2));
    }
}
