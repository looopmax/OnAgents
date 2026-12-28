//! Desktop process entry point. Other platforms link onagents-runtime.
#[cfg(all(target_os = "linux", not(target_env = "ohos")))]
mod linux;

#[cfg(all(target_os = "linux", not(target_env = "ohos")))]
fn main() -> std::io::Result<()> {
    linux::run()
}

#[cfg(not(all(target_os = "linux", not(target_env = "ohos"))))]
fn main() -> std::process::ExitCode {
    eprintln!("此可执行文件只提供 Linux 进程适配。其他平台可嵌入 onagents-runtime。");
    std::process::ExitCode::FAILURE
}
