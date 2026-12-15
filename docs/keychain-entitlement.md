# 为什么整包重签会导致 `Failed to save password (-34018)`

## 报错

保存连接密码时弹窗：

```
Failed to save password Error code: -34018
```

`-34018` = `errSecMissingEntitlement`：当前进程缺少访问目标 Keychain 条目所需的 entitlement。

## 原因

Navicat 把连接密码存进 macOS Keychain 的一个**访问组**：

```
VH7G2MRF27.com.prect.Navicat.conn_common_access_group
```

（前缀 `VH7G2MRF27` 是 PremiumSoft 的 Apple Team ID；该字符串在主程序 `Navicat Premium` 里）

macOS 要求：使用某个 keychain access group 的进程，其**主程序签名**必须带有

- `keychain-access-groups`（包含该组）
- `application-identifier`（TeamID.bundleID）
- `com.apple.developer.team-identifier`

这些 entitlement 由 Apple 签发的 Developer ID 证书 / provisioning profile 背书。

### 旧版方案为什么会丢

旧版脚本（修补后**整包** ad-hoc 重签）做了：

1. 改 `libcc.dylib` → 整包签名失效
2. `codesign --force --deep --sign - --entitlements <最小集合>` 重签整个 App

ad-hoc 签名不能携带 Apple 签发的"restricted entitlement"，`application-identifier` / `keychain-access-groups` 全都会丢（硬塞进 entitlements.plist 会被 AMFI 直接杀掉进程，或不被信任）。
结果主程序没了 keychain entitlement → 任何带访问组的 Keychain 操作返回 `-34018`。

**把组名补进 entitlements.plist 也没用**：ad-hoc 没有 Team ID；用自己的证书重签，Team ID 也不是 `VH7G2MRF27`，无法认领厂商的访问组。

## 修复：只改并只签 `libcc.dylib`

- 补丁只落在 `libcc.dylib`；
- `codesign --force --sign - libcc.dylib` 只重签这一个库；
- 主程序 `Navicat Premium`、`embedded.provisionprofile`、`_CodeSignature/CodeResources`、原 entitlements **全部保持官方原样**。

进程的 entitlements 来自**主程序**的签名——主程序没动，`keychain-access-groups` 还在，Keychain 访问组照常可用。
App 本身自带 `com.apple.security.cs.disable-library-validation`，因此加载 ad-hoc 签名的 libcc 没有问题。

## 验证（18.0.7，只签 libcc）

在测试副本进程里注入一个小探针，用带访问组的查询访问 Keychain：

```
group-query status=-25300        # errSecItemNotFound（查询被允许，只是没有这个条目）
default-query status=-25300
bundle-id=com.navicat.NavicatPremium
```

对比：整包 ad-hoc 重签的版本会得到 `-34018`（errSecMissingEntitlement）。

另外：
- `codesign --verify --deep` / `spctl` 会报 `nested code is modified or invalid`（libcc 的 hash 与主程序资源封印不一致）——**预期之内**；
- 实测 LaunchServices 启动（`open`）正常，App 主界面正常，无试用弹窗。
- 若首次启动被 Gatekeeper 拦截（浏览器下载带 quarantine），执行
  `xattr -dr com.apple.quarantine "/Applications/Navicat Premium 18.app"`。

## 从旧版方案迁移

如果之前已经跑过旧版 `build_and_install.sh`（整包重签）：

1. 卸载并用官网 dmg 重新安装**官方版** `Navicat Premium 18.app`；
2. 再运行新版脚本（会检查主程序是否官方 Developer ID 签名，非官方会直接拒绝）。

若手里还有 `.orig.app` 备份，也可先 `scripts/restore.sh` 还原，再跑新版脚本。
