fn main() {
    println!("cargo:rerun-if-changed=../../protocols/local.proto");
    prost_build::Config::new()
        .type_attribute(".", "#[derive(serde::Serialize, serde::Deserialize)]")
        // Persisted v1 task JSON predates team IDs and per-draft conversations.
        .field_attribute("TaskRow.team_id", "#[serde(default)]")
        .field_attribute("TaskRow.team_name", "#[serde(default)]")
        .field_attribute("Task.budget_exhausted", "#[serde(skip)]")
        .field_attribute("Task.step", "#[serde(default)]")
        .field_attribute("Task.turns", "#[serde(default)]")
        .field_attribute("Draft.turns", "#[serde(default)]")
        .compile_protos(&["../../protocols/local.proto"], &["../../protocols"])
        .expect("compile local.proto");
}
