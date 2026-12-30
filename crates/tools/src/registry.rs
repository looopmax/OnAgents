//! First-party deterministic tools. No filesystem handles, provider IDs,
//! ambient network, subprocesses, or general expression evaluation. Inputs
//! are either integers or indices into this invocation's approved snapshot.
use crate::{MAX_FILES, MAX_TOTAL_BYTES};
use serde::Deserialize;
use serde_json::json;
use std::time::{Duration, Instant};

pub const MAX_REQUEST: usize = 768;
pub const MAX_RESPONSE: usize = 3072;
pub const TIME_LIMIT: Duration = Duration::from_millis(250);
pub const MAX_ROUNDS: u32 = 4;
pub const PREFIX: &str = "OA_TOOL ";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Permission {
    Calculation,
    ApprovedDocuments,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Calculate,
    Find,
    Lines,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Cancellation {
    Cooperative,
}

pub struct Descriptor {
    pub kind: Kind,
    pub name: &'static str,
    /// Single canonical model input. Other fields are rejected, not ignored.
    pub example: &'static str,
    pub purpose: &'static str,
    pub result: &'static str,
    pub permission: Permission,
    pub timeout: Duration,
    pub cancellation: Cancellation,
}

pub const BUILTINS: &[Descriptor] = &[
    Descriptor {
        kind: Kind::Calculate,
        name: "calculate",
        example: r#"{"tool":"calculate","op":"mul","a":12,"b":7}"#,
        purpose: "两个整数的加减乘和整除，op 为 add、sub、mul 或 div",
        result: "value 为结果，整除时另有 remainder 余数",
        permission: Permission::Calculation,
        timeout: TIME_LIMIT,
        cancellation: Cancellation::Cooperative,
    },
    Descriptor {
        kind: Kind::Find,
        name: "find",
        example: r#"{"tool":"find","document":1,"query":"日期"}"#,
        purpose: "在指定资料中按原文查找关键词，最多 8 行",
        result: "matches 为行号数组，更多匹配用 more 标明",
        permission: Permission::ApprovedDocuments,
        timeout: TIME_LIMIT,
        cancellation: Cancellation::Cooperative,
    },
    Descriptor {
        kind: Kind::Lines,
        name: "lines",
        example: r#"{"tool":"lines","document":1,"start":1,"count":2}"#,
        purpose: "从指定行读取 1 至 3 行资料，资料和行都从 1 开始",
        result: "rows 含行号、原文和截短标记",
        permission: Permission::ApprovedDocuments,
        timeout: TIME_LIMIT,
        cancellation: Cancellation::Cooperative,
    },
];

impl Kind {
    pub fn descriptor(self) -> &'static Descriptor {
        BUILTINS
            .iter()
            .find(|d| d.kind == self)
            .expect("each built-in tool is registered")
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Operation {
    Add,
    Sub,
    Mul,
    Div,
}

#[derive(Deserialize)]
#[serde(tag = "tool", rename_all = "lowercase", deny_unknown_fields)]
enum Request {
    Calculate {
        op: Operation,
        a: i64,
        b: i64,
    },
    Find {
        document: u32,
        query: String,
    },
    Lines {
        document: u32,
        start: u32,
        count: u32,
    },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Failure {
    Invalid,
    Denied,
    OutOfRange,
    Cancelled,
    TimedOut,
    Budget,
}

impl Failure {
    pub fn message(self) -> &'static str {
        match self {
            Self::Invalid => "工具请求不符合格式，或选择了不支持的工具。",
            Self::Denied => "该操作超出本次任务的工具授权。",
            Self::OutOfRange => "工具参数或结果超出允许范围。",
            Self::Cancelled => "工具调用已取消。",
            Self::TimedOut => "工具调用超时，已停止本轮。",
            Self::Budget => "本轮工具次数或模型调用预算已用完。",
        }
    }
}

pub struct Execution {
    pub kind: Option<Kind>,
    /// A slot in the approved array, never a path or file handle.
    pub document: Option<u32>,
    pub elapsed: Duration,
    pub result: Result<String, Failure>,
}

/// Constructed by the trusted adapter from frozen capabilities. It is never
/// deserialized from a model response and has no way to inspect other files.
pub struct Scope<'a> {
    pub calculation: bool,
    pub approved: &'a [String],
}

impl Scope<'_> {
    pub fn available(&self, d: &Descriptor) -> bool {
        match d.permission {
            Permission::Calculation => self.calculation,
            Permission::ApprovedDocuments => !self.approved.is_empty(),
        }
    }

    fn document(&self, slot: u32) -> Result<&str, Failure> {
        if self.approved.len() > MAX_FILES
            || self.approved.iter().map(|s| s.len() as u64).sum::<u64>() > MAX_TOTAL_BYTES
        {
            return Err(Failure::Denied);
        }
        let index = slot.checked_sub(1).ok_or(Failure::Denied)? as usize;
        self.approved
            .get(index)
            .map(String::as_str)
            .ok_or(Failure::Denied)
    }

    /// A normal text answer returns None. Once the dedicated prefix is
    /// present a malformed command is an error and cannot become a draft.
    pub fn execute(
        &self,
        text: &str,
        remaining: Duration,
        allowed: bool,
        mut cancelled: impl FnMut() -> bool,
    ) -> Option<Execution> {
        let text = text.trim();
        if !text.starts_with("OA_TOOL") {
            return None;
        }
        let started = Instant::now();
        let mut kind = None;
        let mut document = None;
        let result = (|| {
            let raw = text
                .strip_prefix(PREFIX)
                .filter(|raw| raw.len() <= MAX_REQUEST)
                .ok_or(Failure::Invalid)?;
            let request: Request = serde_json::from_str(raw).map_err(|_| Failure::Invalid)?;
            let tool = match request {
                Request::Calculate { .. } => Kind::Calculate,
                Request::Find { .. } => Kind::Find,
                Request::Lines { .. } => Kind::Lines,
            };
            kind = Some(tool);
            let spec = tool.descriptor();
            if !allowed {
                return Err(Failure::Budget);
            }
            if !self.available(spec) {
                return Err(Failure::Denied);
            }
            let mut check = || {
                if cancelled() {
                    Err(Failure::Cancelled)
                } else if started.elapsed() >= remaining.min(spec.timeout) {
                    Err(Failure::TimedOut)
                } else {
                    Ok(())
                }
            };
            check()?;
            let value = match request {
                Request::Calculate { op, a, b } => {
                    let value = match op {
                        Operation::Add => a.checked_add(b),
                        Operation::Sub => a.checked_sub(b),
                        Operation::Mul => a.checked_mul(b),
                        Operation::Div => a.checked_div(b),
                    }
                    .ok_or(Failure::OutOfRange)?;
                    if matches!(op, Operation::Div) {
                        json!({"value":value,"remainder":a%b})
                    } else {
                        json!({"value":value})
                    }
                }
                Request::Find {
                    document: slot,
                    query,
                } => {
                    let source = self.document(slot)?;
                    document = Some(slot);
                    if query.trim().is_empty()
                        || query.chars().count() > 64
                        || query.chars().any(char::is_control)
                    {
                        return Err(Failure::Invalid);
                    }
                    let mut matches = vec![];
                    let mut more = false;
                    for (index, line) in source.lines().enumerate() {
                        if index % 32 == 0 {
                            check()?;
                        }
                        if line.contains(&query) {
                            if matches.len() == 8 {
                                more = true;
                                break;
                            }
                            matches.push(index + 1);
                        }
                    }
                    json!({"matches":matches,"more":more})
                }
                Request::Lines {
                    document: slot,
                    start,
                    count,
                } => {
                    let source = self.document(slot)?;
                    document = Some(slot);
                    if start == 0 || !(1..=3).contains(&count) {
                        return Err(Failure::Invalid);
                    }
                    let mut rows = vec![];
                    for (index, line) in source
                        .lines()
                        .enumerate()
                        .skip(start as usize - 1)
                        .take(count as usize)
                    {
                        check()?;
                        let excerpt: String = line.chars().take(140).collect();
                        rows.push(json!({"line":index+1,"text":excerpt,"truncated":excerpt.len()<line.len()}));
                    }
                    if rows.is_empty() {
                        return Err(Failure::OutOfRange);
                    }
                    json!({"rows":rows})
                }
            };
            check()?;
            let encoded = value.to_string();
            if encoded.len() > MAX_RESPONSE {
                return Err(Failure::OutOfRange);
            }
            Ok(encoded)
        })();
        Some(Execution {
            kind,
            document,
            result,
            elapsed: started.elapsed(),
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;

    fn run(text: &str, files: &[String]) -> Result<Value, Failure> {
        Scope {
            calculation: true,
            approved: files,
        }
        .execute(
            &format!("{PREFIX}{text}"),
            Duration::from_secs(1),
            true,
            || false,
        )
        .unwrap()
        .result
        .map(|text| serde_json::from_str(&text).unwrap())
    }

    #[test]
    fn descriptor_examples_are_executable_and_unambiguous() {
        let mut names = std::collections::HashSet::new();
        for spec in BUILTINS {
            assert!(names.insert(spec.name));
            assert_eq!(spec.kind.descriptor().name, spec.name);
            let v: Value = serde_json::from_str(spec.example).unwrap();
            assert_eq!(v["tool"], spec.name);
            assert_eq!(spec.cancellation, Cancellation::Cooperative);
            let result = run(spec.example, &["日期 1\n地址 2".to_owned()]).unwrap();
            assert!(result.is_object());
        }
    }

    #[test]
    fn refusal_precedes_execution_and_a_request_cannot_contain_another_action() {
        for raw in [
            r#"{"tool":"command","args":["pwd"]}"#,
            r#"{"tool":"find","document":1,"query":"日期","path":"private.txt"}"#,
            r#"{"tool":"calculate","op":"mul","a":2,"b":4,"a":3}"#,
            r#"{"tool":"calculate","op":"mul","a":"2","b":4}"#,
            r#"{"tool":"lines","document":1,"start":1,"count":4}"#,
            r#"{"tool":"find","document":1,"query":"\n"}"#,
            r#"{"tool":"find","document":1,"query":"a"}{}"#,
        ] {
            assert_eq!(run(raw, &["a".into()]), Err(Failure::Invalid), "{raw}");
        }
        assert_eq!(
            run(&"x".repeat(MAX_REQUEST + 1), &[]),
            Err(Failure::Invalid)
        );
        assert_eq!(run(BUILTINS[2].example, &[]), Err(Failure::Denied));
        assert_eq!(
            run(
                r#"{"tool":"lines","document":2,"start":1,"count":1}"#,
                &["a".into()]
            ),
            Err(Failure::Denied)
        );
        let scope = Scope {
            calculation: false,
            approved: &[],
        };
        assert_eq!(
            scope
                .execute(
                    &format!("{PREFIX}{}", BUILTINS[0].example),
                    TIME_LIMIT,
                    true,
                    || false
                )
                .unwrap()
                .result,
            Err(Failure::Denied)
        );
        assert!(scope
            .execute(
                &format!("示例 {PREFIX}{}", BUILTINS[0].example),
                TIME_LIMIT,
                true,
                || false
            )
            .is_none());
    }

    #[test]
    fn checked_integer_operations_cannot_escape_into_an_expression_evaluator() {
        for (op, value) in [("mul", -12), ("sub", -8), ("add", -4), ("div", -3)] {
            let r = run(
                &json!({"tool":"calculate","op":op,"a":-6,"b":2}).to_string(),
                &[],
            )
            .unwrap();
            assert_eq!(r["value"], value);
        }
        for (op, a, b) in [
            ("div", 1_i64, 0),
            ("div", i64::MIN, -1),
            ("add", i64::MAX, 1),
            ("sub", i64::MIN, 1),
            ("mul", i64::MAX, 7),
        ] {
            assert_eq!(
                run(
                    &json!({"tool":"calculate","op":op,"a":a,"b":b}).to_string(),
                    &[]
                ),
                Err(Failure::OutOfRange)
            );
        }
    }

    #[test]
    fn documents_are_bounded_literal_queries_and_unicode_safe_rows() {
        let documents = [format!(
            "零\n{}\n{}",
            "日".repeat(141),
            "日期 ab\n".repeat(30)
        )];
        let found = run(BUILTINS[1].example, &documents).unwrap();
        assert_eq!(found, json!({"matches":[3,4,5,6,7,8,9,10],"more":true}));
        let literal = run(r#"{"tool":"find","document":1,"query":".*"}"#, &documents).unwrap();
        assert_eq!(literal, json!({"matches":[],"more":false}));
        let read = run(BUILTINS[2].example, &documents).unwrap();
        assert_eq!(
            read["rows"][1],
            json!({"line":2,"text":"日".repeat(140),"truncated":true})
        );
        assert_eq!(
            run(
                r#"{"tool":"lines","document":1,"start":4294967295,"count":2}"#,
                &documents
            ),
            Err(Failure::OutOfRange)
        );
    }

    #[test]
    fn budget_cancellation_and_deadline_fail_closed() {
        let docs = ["x\n".repeat(100)];
        let s = Scope {
            calculation: true,
            approved: &docs,
        };
        let call = format!("{PREFIX}{}", BUILTINS[1].example);
        assert_eq!(
            s.execute(&call, Duration::ZERO, true, || false)
                .unwrap()
                .result,
            Err(Failure::TimedOut)
        );
        assert_eq!(
            s.execute(&call, TIME_LIMIT, false, || false)
                .unwrap()
                .result,
            Err(Failure::Budget)
        );
        let mut poll = 0;
        assert_eq!(
            s.execute(&call, TIME_LIMIT, true, || {
                poll += 1;
                poll >= 3
            })
            .unwrap()
            .result,
            Err(Failure::Cancelled)
        );
    }
}
