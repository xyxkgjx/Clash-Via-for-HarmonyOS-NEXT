# 用 DevEco Studio 从源码构建 Clash Via

**在 Windows x64 上，用 DevEco Studio 打开项目，配置签名后点击 Run 即可。** 首次构建会自动下载并编译 Go 工具链和 Mihomo 内核，无需预装 Go 或手动执行脚本。

## 1. 获取主分支源码

安装 Git for Windows 和 DevEco Studio，确保已安装 HarmonyOS SDK（目标版本 `26.0.1`，含 Native SDK）。构建还会调用 Windows PowerShell 5.1 和 `curl.exe`。确保 DevEco Studio 能从 PATH 找到 Git。项目目录请使用较短且不含空格的路径，例如 `E:\Code\DevEco\ClashVia`。

**首次克隆**　用 DevEco Studio 克隆 [Clash Via 主分支](https://github.com/xyxkgjx/Clash-Via-for-HarmonyOS-NEXT/tree/main)，或在存放项目的目录执行以下命令。

```powershell
git clone --branch main https://github.com/xyxkgjx/Clash-Via-for-HarmonyOS-NEXT.git ClashVia
```

**已有工程**　确认当前分支为 `main`，执行 **Git → Pull** 或 `git pull --ff-only origin main`，然后同步工程。可以继续使用原有签名配置。

## 2. 签名并运行

1. 打开包含 `hvigorfile.ts` 的项目根目录，等待同步完成。连接已开启调试的设备。
2. 在 **File → Project Structure → Signing Configs** 登录华为账号，勾选 **Automatically generate signature**。使用自己的设备签名，请勿提交签名文件。
3. 选择 **entry** 和目标设备，点击 **Run**。首次构建需要联网，可能耗时数分钟。可在 Build 窗口搜索 `[ViaCore]` 查看进度。
4. Hvigor 的 `prepareViaCore` 任务会在 Ninja 链接前准备 Go 1.27.5、应用鸿蒙补丁、拉取 Mihomo v1.19.36 并编译两个架构。看到 `Core build completed` 后，DevEco 会继续编译、检查 TLS、打包、签名和安装。

## 3. 检查结果与再次运行

- 内核产物位于 `entry/src/main/cpp/prebuilt/<ABI>/`。默认生成 `arm64-v8a`、`x86_64` 两个目录，各含 `libclash.a` 和 `libclash.h`。
- 再次点击 **Run**，输入和产物未变化时会显示 `Using cached core`。若静态库或头文件缺失，Hvigor 和 Ninja 均可触发对应架构的补建。修改桥接源码、构建脚本、补丁或本地 Mihomo 后，会重新调用 Go 构建。
- CMake 在链接每个 `libclash_napi.so` 后调用 SDK 的 `llvm-readelf`。ARM64 应有 `R_AARCH64_TLSDESC`，不能含 `R_AARCH64_TLS_TPREL`。x86_64 应有 `R_X86_64_DTPMOD64`，不能含 `R_X86_64_TPOFF`。检查失败将中止打包。
- 安装后先结束应用进程，再从桌面冷启动。确认能进入首页后，测试切后台、回前台和代理连接。若闪退，请记录机型、系统版本、Git 提交号和包含 `libclash_napi.so`、`Error relocating` 或 `dlopen` 的 HiLog。请隐去个人信息、订阅地址、节点和密钥。

## 4. 首次构建遇到问题

- **未找到 SDK**　检查 Native SDK 是否已安装。自定义安装目录可将环境变量 `DEVECO_SDK_HOME` 设为 DevEco Studio 的 `sdk` 目录，例如 `D:\Program Files\Huawei\DevEco Studio\sdk`。更新环境变量后重启 DevEco Studio。
- **下载或编译失败**　查看 Build 窗口第一处 `[ViaCore]` 错误，确认 GitHub、Go 下载站和 Go 模块代理可访问。解决问题后再次点击 Run。
- **Ninja 提示缺少 `libclash.a`**　确认已更新到 `main` 最新提交并同步工程，检查 Build 窗口中 `prepareViaCore` 和 `[ViaCore]` 的输出。若需单独排查，可在项目根目录执行以下命令。正常运行无需这一步。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\core\scripts\build-core-ohos.ps1 -Arch all
```

手动脚本还支持 `-Arch arm64` 和 `-Arch x86_64`。默认 Run 会准备两套库，以匹配工程的 `abiFilters`。

## 依赖下载、补丁与缓存

- 脚本从 [Go 下载站](https://go.dev/dl/) 获取 `go1.27.5.windows-amd64.zip`。SHA-256 为 `d32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847`。下载受限时可将同名官方压缩包放入项目的 `tools` 目录，脚本仍会检查摘要。
- [Go 补丁](../core/patches/go1.27.5-ohos.patch) 调整动态库启动参数、ARM64 和 x86_64 的线程局部存储访问，并修改 x86 指令生成。脚本在项目内重建 `cmd/asm` 和 `cmd/compile`，不修改系统 Go。该工具链只供本工程使用，请勿将其设为全局 Go。见 [Go 许可](../core/patches/GO-LICENSE.txt)。
- 首次运行将 [Mihomo v1.19.36](https://github.com/MetaCubeX/mihomo/tree/d3dadabf36a8bc9b957f3b023e2b41d47cc17cd0) 克隆到 `core/mihomo` 并校验提交号。已有目录版本不符时，请先将其另存到其他位置。脚本不会重置已有修改。
- 脚本沿用 Go 模块代理配置，使用 `-mod=readonly`。遇到依赖下载超时，请检查 GitHub、Go 下载站及模块代理的连通性，可按需设置 `GOPROXY` 环境变量并重启 DevEco Studio。不要关闭校验。
- 后续运行会复用项目内与补丁匹配的工具链和编译缓存。带补丁的 Go 和缓存存放在项目的 `tools` 目录。

感谢 [@thm1118 在 PR #2 中的报告和验证](https://github.com/xyxkgjx/Clash-Via-for-HarmonyOS-NEXT/pull/2)。项目沿用 v1.1.2-beta.2 发布环境的双架构 Go 补丁，并采纳保留模块代理配置、只读解析依赖及补充构建说明的建议。
