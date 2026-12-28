fn main() {
    println!("cargo:rerun-if-changed=../demo.proto");
    prost_build::Config::new()
        .compile_protos(&["../demo.proto"], &[".."])
        .expect("compile demo.proto");
}
