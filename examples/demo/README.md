# OnAgents · 模拟群聊

这是独立演示，使用 [Dart 内存服务](../../packages/demo)和 [demo.v1](../../protocols/demo.proto)。运行它无需真实模型或生产 Host。原生入口由[准备脚本](../../tool/prepare_demo.py)在仓库根目录的 `build/demo` 下生成，应用标识和生产客户端分离。只修改 `examples/demo` 下的源码，修改后重新生成。演示窗口不用于验证生产客户端的单例。

## 单独运行模拟客户端

当前锁文件已用 Flutter 3.41.0、Dart 3.11.0 验证。先执行 `flutter doctor -v`，按目标平台安装工具。Linux 需 GTK 3 开发包、Clang、CMake、Ninja、pkg-config、GLES 和中文字体。Debian 可用 `libgles2`、`libgles-dev` 和 `fonts-noto-cjk`。以下命令从仓库根目录执行。

```sh
python3 tool/prepare_demo.py --platforms=linux,android
cd build/demo
flutter run -d linux
```

省略 `--platforms` 可生成全部五个标准 Flutter 原生入口。其他原生设备用 `flutter devices` 查看并替换设备 ID。默认单机模拟，首次打开时有一条待批准任务。可以直接输入群消息，或在「私聊」添加智能体、在「群聊」创建新组并指定负责人。普通消息不派工。当前脚本只演示周报。自定义职责和指令作为配置展示，不会触发真实推理。设置中的重置仅清除当前单机样例。

运行 `flutter build linux --release` 后要保留整个 bundle 目录。Android 开发环境使用 SDK 36 和 JDK 21。用 `flutter build apk --release --split-per-abi` 生成各架构的本地体验包，当前仍用开发调试密钥签名，仅限内部测试。请勿上传商店。

## 两端共用一个模拟空间

原生客户端支持 WSS。服务默认只监听本机回环地址，所有连接共享同一份内存状态。该测试服务没有账号认证与生产授权，限受信任的隔离测试环境。只使用合成资料，勿将服务暴露到公网。关闭服务后数据消失。

以下为 Bash 和 OpenSSL 3 的本机演练。在仓库根目录打开两个终端。证书只供开发使用，私钥留在本机。若已有同名目录，请先选用新目录。

```sh
umask 077
mkdir .dev-tls && openssl req -x509 -newkey rsa:2048 -nodes -days 3 \
  -subj /CN=localhost -addext 'subjectAltName=IP:127.0.0.1,DNS:localhost' \
  -keyout .dev-tls/key.pem -out .dev-tls/cert.pem
cd packages/demo
dart pub get --enforce-lockfile
dart run bin/server.dart ../../.dev-tls/cert.pem ../../.dev-tls/key.pem
```

另一终端只加载公有证书。Android 模拟器可先用 `adb reverse tcp:9443 tcp:9443` 将模拟器回环地址映射到开发机上的同一服务。

```sh
CA=$(openssl x509 -in .dev-tls/cert.pem -outform DER | openssl base64 -A)
python3 tool/prepare_demo.py --platforms=linux,android
cd build/demo
flutter run -d linux --dart-define=DEMO_WSS=wss://127.0.0.1:9443/demo \
  --dart-define=DEMO_CA_DER="$CA"
```

查看设置确认模拟 WSS 已连接。两端分别批准同一申请，确认只有一个决定生效。让一端模拟断线，另一端验收，重连后检查结果只出现一次。使用真实局域网时，仅在隔离网络中将服务的 `DEMO_BIND` 设置为测试网卡地址，同时更新证书 SAN、URL 和客户端的公有证书参数。

## 开发验证

在根目录执行 `./tool/check.sh`。需要 Bash、OpenSSL、Flutter、protoc 和带 rustfmt 的 Rust 工具链。模拟客户端运行不需要 Rust。生成代码及跨语言互测说明见 [protocols](../../protocols/README.md)。

在生成的 `build/demo` 目录用 `flutter run --profile -d linux -t tool/stream_profile.dart` 运行渲染测试。带 1 万条历史的会话每 50 ms 接收四个成员各一条片段，持续 60 秒。观察末端持续更新，进程输出 ONAGENTS_PROFILE 摘要后退出。用 build 和 raster 两个耗时中的较大值与 16.67 ms 比较。内容错误、帧样本不足或慢帧率未达标时，直接运行的原生进程退出码为非零。

## 用浏览器评审界面

可选的浏览器演示共用演示源码和锁定依赖，只运行内置样例。Debian 上需安装 Python 3、fontTools、`fonts-noto-cjk` 以及 Flutter Web 构建工具。仓库根目录执行 `python3 tool/build_web_demo.py`，将生成的 `dist/OnAgents-0.4.2-web-demo.zip` 解压到静态 HTTP 服务的根目录。请勿直接用 `file://` 打开。仅在本机评审时可在解压目录执行 `python3 -m http.server 8080 --bind 127.0.0.1`。

CanvasKit、界面图标和简体中文字体随包提供。构建脚本使用临时目录，字体不会装进原生应用。此演示不提供模拟 WSS、原生文件访问、移动平台权限或后台处理能力。
