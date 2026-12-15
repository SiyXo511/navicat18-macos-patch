# Navicat Premium 18 (macOS) 永久试用补丁

把 **Navicat Premium 18 (macOS arm64)** 的 14 天试用判断补丁成"永远有效"，
无需激活、无需序列号、不联网校验，保留全部本地功能、连接配置与**钥匙串里的密码**。

> 本项目仅用于 macOS 逆向工程学习与研究，请在**你自己拥有授权/环境**的前提下使用。
> 喜欢这个软件请购买正版。

---

## 1. 适用环境

| 项 | 值 |
|---|---|
| 系统 | macOS（Apple Silicon / arm64），实测 macOS 27.0 |
| App | Navicat Premium **18.0.6**（build 323）/ **18.0.7**，arm64 |
| 目标文件 | `Navicat Premium 18.app/Contents/Frameworks/libcc.dylib` |
| 原始 libcc sha256 | 18.0.6：`037da53b853022d5bb47a08bfea47ed2ae062877c026ab809a1ef44e17c7bac2`<br>18.0.7：`695f458ea4faa601eba141a5882962493cc25a609706c57719205877802bc257` |

其他 18.x 版本大概率同样适用，但函数偏移会变——脚本会自动定位，定位失败时看 [docs/analysis.md](docs/analysis.md) 里的方法重新找。

---

## 2. 原理一句话

App 启动时会调用 `libcc.dylib` 里的一个函数判断"当前时间是否在 `[首次使用, 首次使用 + 14 天)` 区间内"：

```asm
add  x8, x0, #0x127000
add  x2, x8, #0x500        ; x2 = x0 + 0x127500 = x0 + 1,209,600 秒 = 14 天
cmp  x0, x21
ccmp x2, x21, #0x8, le
cset w22, ge               ; 返回：现在是否还在试用期
```

把函数入口改成 `mov w0, #1 ; ret`，它就永远返回"试用有效"，同时因为提前返回，
连"试用提醒"弹窗也不会再出现。

原始字节 → 补丁字节：

```
入口: ff 03 01 d1 f6 57 01 a9   (sub sp, sp, #0x40 ...)
改为: 20 00 80 52 c0 03 5f d6   (mov w0, #1; ret)
```

---

## 3. 关键：只改 libcc，不要整包重签

改完 `libcc.dylib` 后只需**对 libcc 单独做 ad-hoc 重签**，**主程序 `Navicat Premium` 的官方 Developer ID 签名、entitlements、provisioning profile 全部保持原样**。

为什么必须这样（这是绕开 `-34018` 的关键）：

- Navicat 把连接密码存进 Keychain，访问组是 `VH7G2MRF27.com.prect.Navicat.conn_common_access_group`（前缀是厂商的 Team ID）；
- 访问组权限来自**主程序签名里的 `keychain-access-groups` + `application-identifier` entitlement**，由 Apple 签发，ad-hoc 签名拿不到；
- 如果像旧版脚本那样把整个 App 用 ad-hoc 重签，这些 entitlement 会全部丢失 → 保存密码时报 **`Failed to save password Error code: -34018`**（`errSecMissingEntitlement`）；
- 而只动 `libcc.dylib`、保持主程序原签名，主程序的 entitlements 还在，Keychain 访问组照常可用（App 本身带 `disable-library-validation`，允许加载不同签名的 dylib）。

实测（18.0.7，只签 libcc）：进程内带访问组查询 Keychain 返回 `-25300`（item not found，**不是** `-34018`），即权限正常。

> 副作用：`codesign --verify --deep` / `spctl` 会提示 `nested code is modified or invalid`（libcc 的 hash 变了，主程序资源封印对不上）——**这是预期的**，不影响本机启动和运行（LaunchServices 不校验资源封印）。

---

## 4. 一键构建安装

**前置**：从官网安装好**官方版**（先别启动）。

官方 dmg 默认会把 App 装成 `/Applications/Navicat Premium.app`；为了和旧版共存也可以装成
`/Applications/Navicat Premium 18.app`。脚本两个名字都会自动找；也可以手动把路径作为参数传入：

```bash
./scripts/build_and_install.sh "/Applications/Navicat Premium.app"
```

> 如果你之前跑过旧版脚本（整包 ad-hoc 重签），请先卸载并从官网 dmg 重新安装官方版，再执行下面的脚本。
> 脚本会自动检查主程序是否还是官方签名、版本是否为 18.x。

```bash
git clone https://github.com/SiyXo511/navicat18-macos-patch.git
cd navicat18-macos-patch
chmod +x scripts/*.sh
sudo ./scripts/build_and_install.sh
```

脚本会依次做：

1. 自动找到官方 App 并复制到临时目录（**原版不动**；依次找 `Navicat Premium 18.app`、`Navicat Premium.app`）
2. 自动定位并打补丁到 `libcc.dylib`
3. **只**对 `libcc.dylib` 做 ad-hoc 重签（主程序原签名 / entitlements 保持不动）
4. 把原版改名成 `*.orig.app` 备份
5. 把补丁版装回原路径

完成后启动（路径按你的实际 App 文件名）：

```bash
open -a "/Applications/Navicat Premium 18.app"   # 或 "/Applications/Navicat Premium.app"
```

应直接进入主界面，**无试用弹窗、无过期拦截**；保存密码、读取已存密码正常。

> 若首次启动提示"已损坏/无法打开"（浏览器下载的 dmg 带 quarantine），执行：
> `xattr -dr com.apple.quarantine "/Applications/Navicat Premium.app"`（路径按实际文件名）。

> 老版本脚本在 macOS 自带的 bash 3.2 下会把紧跟在变量后面的中文标点当作变量名的一部分，
> 找不到 App 时会误报 `APP_SRC?: unbound variable`——已修复（变量改用 `${VAR}` 写法）。

---

## 5. 手动步骤（想自己来）

```bash
APP="/Applications/Navicat Premium 18.app"
WORK=$(mktemp -d)
ditto "$APP" "$WORK/Navicat Premium 18.app"

# 1) 打补丁
python3 scripts/patch_libcc.py "$WORK/Navicat Premium 18.app/Contents/Frameworks/libcc.dylib"

# 2) 只对 libcc.dylib 做 ad-hoc 重签（不要用 --deep 签整个 App！）
codesign --force --sign - "$WORK/Navicat Premium 18.app/Contents/Frameworks/libcc.dylib"

# 3) 替换安装（先备份原版）
mv "$APP" "/Applications/Navicat Premium 18.orig.app"
ditto "$WORK/Navicat Premium 18.app" "$APP"
```

---

## 6. 其他脚本

| 脚本 | 作用 |
|---|---|
| `scripts/patch_libcc.py` | 定位 + 打补丁（支持 `--dry-run` 只看是否定位成功） |
| `scripts/build_and_install.sh` | 一键复制 / 打补丁 / 只签 libcc / 安装 |
| `scripts/disable_update.sh` | 关闭 Sparkle 自动更新（防止更新把补丁覆盖掉） |
| `scripts/restore.sh` | 从 `.orig.app` 备份还原原版 |

关闭自动更新（**建议装完就做**）：

```bash
./scripts/disable_update.sh
```

注意：菜单里的「检查更新…」是手动入口，别点。

---

## 7. 注意事项

1. **不要整包 ad-hoc 重签**。主程序保持官方 Developer ID 签名，这样才能保留 `keychain-access-groups` 等 entitlement，密码功能才正常。
2. **不要更新 App**。Sparkle 更新会下载官方包替换掉补丁版；`disable_update.sh` 只是关掉自动检查。
3. **App 更新/大版本升级后函数偏移会变**：重新跑 `build_and_install.sh` 即可，脚本会自动重新定位（18.0.6 → 18.0.7 已实测自动定位成功）。
   升级方式：从官网装新官方版 → 再跑一次脚本（不要直接在补丁版上点更新）。
4. 补丁只改试用判断，**不碰注册状态、不碰数据库配置**，已有的连接、查询、偏好都会保留。
5. 若 `codesign --verify --deep` 报 `nested code is modified or invalid`，属于预期现象（libcc hash 变了），不影响使用。
6. 补丁版重启、开关机后依然有效（补丁写进 `libcc.dylib` 文件里，不是内存补丁）。

---

## 8. 目录结构

```
.
├── README.md
├── LICENSE
├── docs/
│   ├── analysis.md          # 逆向分析：怎么找到这个函数的、怎么在新版本里重新定位
│   ├── keychain-entitlement.md  # -34018 报错的原因与"只签 libcc"的修复原理
│   └── research-notes.md    # 附带研究记录（序列号算法、离线激活流程、注入能力）
└── scripts/
    ├── patch_libcc.py
    ├── build_and_install.sh
    ├── disable_update.sh
    └── restore.sh
```

## 9. License

代码部分 MIT，文档 CC BY 4.0。仅供研究学习，请支持正版软件。
