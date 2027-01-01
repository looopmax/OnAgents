fn main() {
    println!("cargo::rustc-check-cfg=cfg(mobile_iroh)");
    let os = std::env::var("CARGO_CFG_TARGET_OS").unwrap();
    // Desktop C ABI tests exercise the same controller as a phone. Other
    // adapters, including Windows, do not embed the network dependency.
    let fixture = matches!(os.as_str(), "macos" | "linux")
        && std::env::var_os("CARGO_FEATURE_CONTROLLER_TEST").is_some();
    if matches!(os.as_str(), "ios" | "android") || fixture {
        println!("cargo::rustc-cfg=mobile_iroh");
    }
}
