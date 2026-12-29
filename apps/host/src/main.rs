//! Desktop process entry point. Mobile platforms own their native lifecycle.
#![cfg_attr(windows, windows_subsystem = "windows")]

#[cfg(windows)]
mod windows;

#[cfg(windows)]
fn main() -> std::io::Result<()> {
    windows::run()
}

#[cfg(any(target_os = "linux", target_os = "macos"))]
mod desktop;

#[cfg(any(target_os = "linux", target_os = "macos"))]
fn main() -> std::io::Result<()> {
    desktop::run()
}

#[cfg(not(any(target_os = "linux", target_os = "macos", windows)))]
fn main() -> std::process::ExitCode {
    eprintln!(
        "此可执行文件提供 Linux、macOS 与 Windows 进程适配。其他平台可嵌入 onagents-runtime。"
    );
    std::process::ExitCode::FAILURE
}
