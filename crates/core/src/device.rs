//! Display metadata has the same limits at local rename, discovery and
//! admission. A valid name or platform conveys no identity or permissions.

pub fn valid_name(name: &str) -> bool {
    !name.is_empty()
        && name.trim() == name
        && name.chars().count() <= 32
        && !name.chars().any(|c| {
            c.is_control() || matches!(c,
                '\u{200b}'..='\u{200f}' | '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}' | '\u{feff}')
        })
}

pub fn valid_profile(name: &str, platform: &str) -> bool {
    valid_name(name)
        && matches!(
            platform,
            "Linux" | "macOS" | "Windows" | "Android" | "iOS" | "HarmonyOS"
        )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn display_bounds_apply_before_storage_and_transport() {
        assert!(valid_profile(&"书".repeat(32), "HarmonyOS"));
        assert!(!valid_profile("书房", "unknown"));
        for bad in [
            "",
            " ",
            " 办公室",
            "卧室\n电脑",
            "电脑\u{202e}",
            &"书".repeat(33),
        ] {
            assert!(!valid_name(bad));
        }
    }
}
