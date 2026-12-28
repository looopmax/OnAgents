fn main() {
    println!("cargo:rerun-if-changed=../../protocols/hosts.proto");
    prost_build::Config::new()
        .type_attribute(
            "onagents.hosts.v1.Party",
            "#[derive(serde::Serialize, serde::Deserialize)] #[serde(deny_unknown_fields)]",
        )
        .type_attribute(
            "onagents.hosts.v1.Header",
            "#[derive(serde::Serialize, serde::Deserialize)] #[serde(deny_unknown_fields)]",
        )
        .compile_protos(&["../../protocols/hosts.proto"], &["../../protocols"])
        .expect("compile hosts.proto");
}
