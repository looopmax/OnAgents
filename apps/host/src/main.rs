//! Desktop process entry point. Other platforms link onagents-runtime.
#[cfg(any(target_os = "linux", target_os = "macos"))]
mod desktop;

#[cfg(any(target_os = "linux", target_os = "macos"))]
fn main() -> std::io::Result<()> {
    desktop::run()
}

#[cfg(not(any(target_os = "linux", target_os = "macos")))]
fn main() -> std::process::ExitCode {
    eprintln!("此可执行文件提供 Linux 与 macOS 进程适配。其他平台可嵌入 onagents-runtime。");
    std::process::ExitCode::FAILURE
}
