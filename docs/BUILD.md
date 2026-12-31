# 用 Windows 从源码构建 Clash Via

本分支用于验证 HarmonyOS 原生库的加载兼容性，基于 `v1.1.2-beta.2`，应用版本号沿用 beta.2。建议在新目录测试，避免旧的静态库和 DevEco 构建缓存影响结果。

## 首次构建

准备 Windows x64、Git for Windows、Windows PowerShell 5.1 或 PowerShell 7、`curl.exe` 和 DevEco Studio。安装工程指定的 HarmonyOS SDK（目标版本 `26.0.1`，含 Native SDK）。不需要另装 Go。选择较短且不含空格的项目路径，例如 `D:\src\ClashVia`。DevEco Studio 的安装路径可以有空格。

在 PowerShell 里进入存放项目的目录，执行以下命令。

```powershell
git clone --branch test/ohos-go-build --single-branch https://github.com/xyxkgjx/Clash-Via-for-HarmonyOS-NEXT.git ClashVia
Set-Location ClashVia
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\core\scripts\build-core-ohos.ps1 -Arch all
```

脚本会查看 `DEVECO_SDK_HOME`，未设置时尝试 C 盘、D 盘的常见安装目录和 PATH 中的 `deveco64.exe`。如果找不到 Native SDK，按实际位置设置当前终端的环境变量，再运行最后一条命令。

```powershell
$env:DEVECO_SDK_HOME = 'D:\Program Files\Huawei\DevEco Studio\sdk'
```

首次构建会下载工具链、Mihomo 和 Go 依赖，并在本地编译。出现 `Core build completed` 后，用 DevEco Studio 打开项目根目录，等待同步完成。在 **File → Project Structure → Signing Configs** 登录华为账号，选择自动签名，然后运行 **entry**。请使用自己的设备签名，不要提交签名文件。

## 验证结果

1. 默认 `-Arch all` 为 `arm64-v8a` 和 `x86_64` 生成 `entry/src/main/cpp/prebuilt/<ABI>/libclash.a` 和 `libclash.h`。只在模块的 `abiFilters` 已限制为相应架构时单用 `-Arch arm64` 或 `-Arch x86_64`。
2. DevEco 链接每个 `libclash_napi.so` 后，CMake 调用 SDK 的 `llvm-readelf` 检查重定位。ARM64 应有 `R_AARCH64_TLSDESC`，不能含 `R_AARCH64_TLS_TPREL`。x86_64 应有 `R_X86_64_DTPMOD64`，不能含 `R_X86_64_TPOFF`。检查失败会中止构建。静态检查不能替代真机测试。
3. 安装后从桌面冷启动，确认能进入首页，再测试切后台、回前台及代理连接。若闪退，请保留机型、系统版本、Git 提交号和启动时包含 `libclash_napi.so`、`Error relocating` 或 `dlopen` 的 HiLog。反馈前请隐去个人信息、订阅地址、节点和密钥。

## 构建来源与缓存

- 脚本从 [Go 下载站](https://go.dev/dl/) 获取 `go1.27.5.windows-amd64.zip`。SHA-256 为 `d32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847`。下载受限时可将同名官方压缩包放入项目的 `tools` 目录，脚本仍会检查摘要。
- [Go 补丁](../core/patches/go1.27.5-ohos.patch) 调整动态库启动参数、ARM64 和 x86_64 的线程局部存储访问，并修改 x86 指令生成。脚本在项目内重建 `cmd/asm` 和 `cmd/compile`，不修改系统 Go。该工具链只供本工程使用，请勿将其设为全局 Go。见 [Go 许可](../core/patches/GO-LICENSE.txt)。
- 首次运行将 [Mihomo v1.19.36](https://github.com/MetaCubeX/mihomo/tree/d3dadabf36a8bc9b957f3b023e2b41d47cc17cd0) 克隆到 `core/mihomo` 并校验提交号。已有目录版本不符时，请先将其另存到其他位置。脚本不会重置已有修改。
- 脚本沿用 Go 模块代理配置，使用 `-mod=readonly`。遇到依赖下载超时，请检查 GitHub、Go 下载站及模块代理的连通性，可按需在当前终端设置 `$env:GOPROXY` 后重试。不要关闭校验。
- 后续运行会复用项目内与补丁匹配的工具链和编译缓存。修改 Go 桥接代码、切换内核版本或更新补丁后请重新执行构建脚本，再在 DevEco 中重新构建 entry。

感谢 [@thm1118 在 PR #2 中的报告和验证](https://github.com/xyxkgjx/Clash-Via-for-HarmonyOS-NEXT/pull/2)。本分支沿用 beta.2 发布环境的双架构 Go 补丁，并采纳保留模块代理配置、只读解析依赖及补充构建说明的建议。
