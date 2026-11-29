# 附带研究记录

以下内容是本次研究过程中顺带确认的 Navicat 18 (macOS) 授权相关细节，
与"永久试用补丁"无直接依赖，仅作技术记录。

## 1. 许可证密钥（序列号）算法

16 位序列号 = **Base32(RFC4648)** 编码的 10 字节，前 2 字节固定 `68 2A`（ASCII `h*`），
后 8 字节是 **DES-ECB（无填充）** 密文，密钥硬编码在 `libcc.dylib` 的 `__data` 段：

```
偏移 0x5731120/0x5731128: E9 7F B0 60 77 45 90 AE   (17.x / 18.x)
偏移 0x5731130:           64 AD F3 2F AE F2 1A 27   (12 版遗留)
```

DES 解密后的 8 字节布局：

| 偏移 | 含义 |
|---|---|
| 0–2 | 随机 |
| 3–4 | 语言：`CE 32` 简体中文 / `AC 88` 英文 |
| 5 | 产品：`65` Premium、`78` SQLite … |
| 6 | 版本：**18 要求高 4 位 ≥ 2（即 ≥ 0x20）**，17 是 0x10 |
| 7 | `FF` |

版本字节校验（libcc `0x2F15DAC` 起）：

```asm
ubfx x24, x22, #48, #8     ; 取第 7 字节
lsr  w8, w24, #4
orr  w25, w8, #0x10
cmp  w25, #0x12            ; 18 的检查（17 是 #0x11）
b.lo fail
```

公开测试向量（来自网络教程，可验证实现正确性）：

```
68 2A 00 00 00 AC 88 78 10 FF  ->  Base32  ->  NAVBSWIWDPIXMD5Z
```

本机实测可用的 18 Premium 中文序列号示例：`NAVCRHAENZ5JCBXI`。

## 2. 离线手动激活流程

- 激活接口：`https://activate.navicat.com/AA8747009.php?v=2`（在线）、`AD9111206.php`
- 断网时点「激活」会得到错误 `90010001`（服务器不可用），弹窗提供「手动激活」按钮；
- 联网时用上面的序列号会得到 `90010003`（服务端拒绝，因为序列号不在官方库里）；
- 「手动激活」窗口会生成 **请求码**（base64，344 字符 ≈ 2048-bit RSA 密文），
  需要拿到 Navicat 官网换取激活码——这一步依赖官方的 RSA 私钥，
  因此离线伪造激活码需要把 App 内置的 RSA 公钥替换成自己的（工作量较大，本项目未涉及）。

## 3. 注入能力（研究用）

Navicat 18 的 entitlements 里自带：

```
com.apple.security.cs.disable-library-validation
com.apple.security.cs.allow-dyld-environment-variables
com.apple.security.cs.allow-unsigned-executable-memory
com.apple.security.cs.allow-jit
```

意味着官方版就可以直接 `DYLD_INSERT_LIBRARIES` 注入自定义 dylib（无需重签名），
可用来做进程内 UI 自动化（绕过辅助功能权限）、内存扫描、函数追踪等研究。

## 4. 数据存放位置

| 数据 | 路径 |
|---|---|
| 授权/试用状态 | `~/Library/Preferences/com.navicat.NavicatPremium.plist` |
| 连接配置 | `~/Library/Application Support/PremiumSoft CyberTech/Navicat CC/Common/conn.plist` |
| 配置/历史 | 同目录 `pref.plist`、`Navicat Premium/` 子目录 |

授权状态与连接配置分开存放，所以"重置试用"理论上可以只清授权部分、保留连接。
