//! Local registry projection for a trusted OnAgents embedding. Slot keys and
//! group names stay local. The network and scheduling layers need no knowledge
//! of the current workspace's team shape, workflow or model backend.
use crate::wire::{ChatAgent, Member, Team};

impl ChatAgent {
    /// Existing local profiles predate the opt-out. Pairing grants are
    /// independent of whether an agent is listed on the account.
    pub fn account_visible(&self) -> bool {
        !self.hidden_from_account.unwrap_or(false)
    }
}

pub struct LocalAgent<'a> {
    pub slot: String,
    pub group: String,
    pub member: &'a Member,
}

pub fn workspace_agents<'a>(primary: Option<&'a Member>, teams: &'a [Team]) -> Vec<LocalAgent<'a>> {
    let mut slots = Vec::new();
    if let Some(member) = primary {
        slots.push(LocalAgent {
            slot: "primary".into(),
            group: String::new(),
            member,
        });
    }
    for team in teams.iter().take(16) {
        for (role, label, m) in [
            ("editor", "编辑", team.editor.as_ref()),
            ("researcher", "资料员", team.researcher.as_ref()),
            ("reviewer", "审校", team.reviewer.as_ref()),
        ] {
            if let Some(member) = m {
                slots.push(LocalAgent {
                    slot: format!("{}/{role}", team.id),
                    group: format!("{} · {label}", team.name),
                    member,
                });
            }
        }
    }
    slots
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn local_slot_follows_identity_not_order_or_display_name() {
        let primary = Member::default();
        let team = |id| Team {
            id,
            editor: Some(Member::default()),
            ..Default::default()
        };
        let teams = [team(20), team(3)];
        let rows = workspace_agents(Some(&primary), &teams);
        assert_eq!(
            rows.iter().map(|a| a.slot.as_str()).collect::<Vec<_>>(),
            ["primary", "20/editor", "3/editor"]
        );
        let reversed = [team(3), team(20)];
        assert_eq!(workspace_agents(None, &reversed)[0].slot, rows[2].slot);
    }
}

impl crate::wire::AgentTuning {
    pub const LOCAL_INPUT: u32 = 6144;
    pub const API_INPUT: u32 = 24000;
    pub const MAX_OUTPUT: u32 = 2048;
    // Static, non-sensitive failures that may be shown in local private chat.
    pub const INPUT_LIMIT: &'static str =
        "本次请求超过该智能体的输入上限。请缩短内容，或在智能体设置中调整输入上下文。";
    pub const OUTPUT_LIMIT: &'static str =
        "回复超出该智能体的输出上限，未保存结果。请要求更简短的回复或调高最大输出。";

    pub fn valid(&self) -> bool {
        let ceiling = if self.api {
            Self::API_INPUT
        } else {
            Self::LOCAL_INPUT
        };
        self.model_id.len() == 64
            && self.model_id.bytes().all(|b| b.is_ascii_hexdigit())
            && self.temperature_tenths <= 20
            && (16..=Self::MAX_OUTPUT).contains(&self.max_output)
            && (512..=ceiling).contains(&self.max_input)
    }
}

#[cfg(test)]
mod tuning_tests {
    use crate::wire::AgentTuning;

    #[test]
    fn generation_ranges_are_checked_before_persistence() {
        let good = AgentTuning {
            model_id: "c".repeat(64),
            temperature_tenths: 0,
            max_input: 512,
            max_output: 16,
            api: false,
        };
        assert!(good.valid());
        for broken in [
            AgentTuning {
                temperature_tenths: 21,
                ..good.clone()
            },
            AgentTuning {
                max_input: 511,
                ..good.clone()
            },
            AgentTuning {
                max_input: 6145,
                ..good.clone()
            },
            AgentTuning {
                max_input: 24001,
                api: true,
                ..good.clone()
            },
            AgentTuning {
                max_output: 15,
                ..good.clone()
            },
            AgentTuning {
                max_output: 2049,
                ..good.clone()
            },
            AgentTuning {
                model_id: "z".repeat(64),
                ..good.clone()
            },
        ] {
            assert!(!broken.valid());
        }
        assert!(AgentTuning {
            api: true,
            max_input: 24000,
            max_output: 2048,
            temperature_tenths: 20,
            ..good
        }
        .valid());
    }
}
