# 在 Windows 上操作集群

Windows 当前提供 Flutter 控制端与独立的 Rust Harness。登录同一 GitHub 账号后，可在侧栏选择电脑上的智能体、私聊、拉群和提交协作目标。模型推理仍由具备执行能力的 Host 完成。窗口关闭时，其他设备上已经开始的推理不依赖该窗口。Windows 创建的群需要窗口恢复联网后继续派发步骤。

![Windows 登录页与独立 Harness 的启动状态，在 Wine 下运行](screenshots/github-windows.png)

## 构建

在 Windows 上安装 Visual Studio 的 C++ 桌面开发工作负载、Flutter 3.41、Python 3、Rust MSVC 工具链、protoc 和 CMake。用 PowerShell 从仓库根目录构建。把 `ONAGENTS_AUTH_CONFIG` 指向仓库外的[公开配置文件](supabase-account.md)，文件里只保留 `supabase_url` 和 `anon_key`。在同一架构上测试客户端与子进程。

```powershell
rustup target add x86_64-pc-windows-msvc
$config = python tool/client_config.py $env:ONAGENTS_AUTH_CONFIG
if ($LASTEXITCODE -ne 0) { throw "Invalid public configuration" }
Set-Location apps/client
flutter pub get --enforce-lockfile
flutter build windows --release "--dart-define-from-file=$config"
Get-ChildItem build/windows/x64/runner/Release/*.exe
```

产物应同时包含 `onagents.exe` 和 `onagents-host.exe`。保留整个目录的 DLL 与 `data`。启动前者即可，不需要另外启动服务。CMake 会为 ARM64 构建选择对应的 Rust 目标，ARM64 原生构建还待验证。

## 进程、账号与权限

- 客户端使用登录会话内的窗口互斥量。重复启动唤回现有窗口。Harness 以 Windows 用户 SID 为范围独占本机命名管道。另一个桌面会话不会取得同一工作区的第二份写权限。
- 启动只查找客户端同目录下的程序。管道限制本用户、本机、一个连接。双方核对进程用户和安装路径，握手成功才传输命令。这些检查不能阻止已控制同一账户并能替换安装文件的程序。
- 命令走后台串行队列。每帧请求至多 64 KiB，回执至多 1 MiB。断开时不自动重试写入。客户端重新连接时读回持久状态。最后一条连接断开后，独立进程最多等候 90 秒再退出。
- 登录使用系统浏览器、GitHub 授权、PKCE S256 与 `http://127.0.0.1:53682/auth/callback`。客户端用当前用户的 DPAPI 加密会话，再原子替换 `%LOCALAPPDATA%\OnAgents\github-session.v1`。退出账号时删除该文件。工作区位于同一目录下的 `Harness`。DPAPI 仅保护登录会话，工作区数据库需另行保护。

## 可以复查的测试

在 Linux x64 上安装 Wine、MinGW-w64 POSIX、Rust 的 `x86_64-pc-windows-gnu` 标准库、Flutter、Dart 和 protoc。最小化安装只有 `wine64` 命令时，运行前设置 `WINE_BIN=wine64`。脚本始终使用全新的临时 Wine 配置，结束后回收，避免操作本人的登录状态。

```sh
(cd tests/integration && flutter pub get --enforce-lockfile)
./tool/check_windows_bridge.sh
```

脚本直接运行 Windows 登录存储、管道客户端和 Rust 可执行文件。检查登录轮换与清除、受限浏览器 URL、拒绝不同程序、重连、停止与显式重新启动。随后经 Dart 传输连接两台独立的 Linux Host，测试账号隔离、私聊、建群与协作目标。账号服务和模型由测试程序替代。

另一次图形实测使用 Flutter 3.41 Windows x64 Release 引擎、AOT 产物、MinGW 编译的窗口与 Windows Rust 调试程序。文件选择插件在临时构建目录移除了 MinGW 头文件重复声明，仓库内保留标准 Visual Studio 构建方式。重复启动后窗口和 Harness 进程号均未变。暂停客户端、强制结束再重开，Harness 进程号保持不变，登录页重新显示已就绪。Wine 的触控板接口会报不支持，此轮只验证窗口与鼠标。

## Windows 真机验收

在干净的 Windows 标准用户环境构建并安装，验证系统浏览器授权、重启后登录恢复与退出、同用户多个桌面会话、对端拒绝、休眠恢复、长时联网和与真机 Host 的双向通信。还要检查签名、升级时独立进程退出与版本兼容、卸载数据策略。Wine 的测试不覆盖这些验收项。
