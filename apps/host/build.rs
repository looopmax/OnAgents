fn main() {
    println!("cargo:rerun-if-changed=../../protocols/local.proto");
    prost_build::Config::new()
        .type_attribute(".", "#[derive(serde::Serialize, serde::Deserialize)]")
        .compile_protos(&["../../protocols/local.proto"], &["../../protocols"])
        .expect("compile local.proto");
}
