fn main() {
    println!("cargo:rerun-if-changed=../../protocols/hosts.proto");
    prost_build::compile_protos(&["../../protocols/hosts.proto"], &["../../protocols"])
        .expect("compile hosts.proto");
}
