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
