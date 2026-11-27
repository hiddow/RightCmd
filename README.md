# RightCmd

使用纯 Swift 编写的轻量级 macOS 菜单栏应用切换器，复刻 **rcmd** 核心交互体验（零第三方依赖、无私有 API）。

按住 **Right Command**（或其他自定义触发键）并敲击应用首字母，即可毫秒级直达目标应用，无需再用 `Command + Tab` 逐个翻找。

## 核心特性

- **Right Command + 首字母瞬切**：基于 `CGEventTap` 与设备级修饰掩码精确区分右 Command（`0x36`）与左 Command，左 Command 原生快捷键完全不受影响，并自动放行 `Right Cmd + Shift + ...` 等组合键。
- **中文输入法与中文应用名友好**：通过 Carbon `TISCopyCurrentASCIICapableKeyboardInputSource` 屏蔽中文输入法干扰；中文应用名（如「访达」「微信」「日历」）自动回退识别 `.app` 英文文件名首字母（`F` / `W` / `C`）。
- **同首字母多应用轮换**：同一首字母对应多个应用时，按住触发键连续按该字母可按最近使用（MRU）顺序依次循环所有候选应用。
- **重复按当前活跃应用**：可在设置中切换为「隐藏当前应用」「切回上一个应用」或「不做操作」。
- **自定义静态绑定**：支持将任意 `A-Z` / `0-9` 固定绑定到指定应用，优先级高于动态匹配，并支持应用未启动时自动打开。
- **长按 HUD 浮层**：按住触发键超过延迟阈值（默认 280 ms）在当前鼠标所在屏幕弹出无焦点毛玻璃快捷键提示面板，快速盲打时自动抑制不闪烁。
- **可更换触发键**：支持 `Right Command`、`Right Option`、`Right Control`、`Left Option`。
- **窗口自动恢复**：借助 Accessibility API 自动取消最小化并抬升目标应用窗口。

## 安装与使用

### 方式一：下载预编译版本

1. 前往 [Releases](https://github.com/hiddow/RightCmd/releases) 下载 `RightCmd-*-arm64.zip` 并解压，将 `RightCmd.app` 拖入 `/Applications`。
2. 由于本开源构建采用 ad-hoc 签名、未经 Apple 公证，首次打开若提示无法验证开发者，可运行以下命令移除隔离属性后再打开：
   ```bash
   xattr -cr /Applications/RightCmd.app
   open /Applications/RightCmd.app
   ```

### 方式二：从源码构建

环境要求：macOS 14.0+、Swift 6.0+（仅需 Apple Command Line Tools，无需完整 Xcode）。

```bash
# 运行核心状态机与切换引擎单元测试
swift test
# 若仅安装 CommandLineTools 且提示缺少 TestingMacros 插件，请附加：
swift test -Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib

# 编译 Release 版本并打包 build/RightCmd.app
./scripts/build_app.sh

# 启动应用
open build/RightCmd.app
```

## 权限与配置说明

1. **辅助功能权限**：首次启动后点击「前往授权」，在「系统设置 → 隐私与安全性 → 辅助功能（或设备控制和数据访问）」中允许 **RightCmd**，授权后自动生效，无需重启。
2. **重编后权限刷新**：如果自行修改源码并重新执行 `./scripts/build_app.sh`，因 ad-hoc 签名哈希变化，需在系统设置中删除旧记录（或执行 `tccutil reset Accessibility dev.local.rightcmd`）后重新授权。
3. **配置文件路径**：`~/Library/Application Support/RightCmd/config.json`。

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
