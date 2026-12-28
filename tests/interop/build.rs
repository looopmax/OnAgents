fn main() {
    println!("cargo:rerun-if-changed=../../protocols/demo.proto");
    prost_build::Config::new()
        .compile_protos(&["../../protocols/demo.proto"], &["../../protocols"])
        .expect("compile demo.proto");
}
