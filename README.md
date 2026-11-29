# Navicat Premium 18 (macOS) 永久试用补丁

> 仓库地址：<https://github.com/SiyXo511/navicat18-macos-patch>

把 **Navicat Premium 18.0.6 (macOS arm64)** 的 14 天试用判断补丁成"永远有效"，
无需激活、无需序列号、不联网校验，保留全部本地功能与已有连接配置。

> 本项目仅用于 macOS 逆向工程学习与研究，请在**你自己拥有授权/环境**的前提下使用。
> 喜欢这个软件请购买正版。

---

## 1. 适用环境

| 项 | 值 |
|---|---|
| 系统 | macOS（Apple Silicon / arm64），实测 macOS 27.0 |
| App | Navicat Premium **18.0.6**，build **323**（arm64） |
| 目标文件 | `Navicat Premium 18.app/Contents/Frameworks/libcc.dylib` |
| 原始 libcc sha256 | `037da53b853022d5bb47a08bfea47ed2ae062877c026ab809a1ef44e17c7bac2`（可选核对） |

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

## 3. 一键构建安装

前置：已从官网安装好官方版 `Navicat Premium 18.app`（先别启动）。

```bash
git clone https://github.com/SiyXo511/navicat18-macos-patch.git
cd navicat18-macos-patch
chmod +x scripts/*.sh
sudo ./scripts/build_and_install.sh
```

脚本会依次做：

1. 把 `/Applications/Navicat Premium 18.app` 复制到临时目录（**原版不动**）
2. 自动定位并打补丁到 `libcc.dylib`
3. 用 `resources/entitlements.plist` 做 ad-hoc 重签名（必须，否则改过的库加载不了）
4. 把原版改名成 `Navicat Premium 18.orig.app` 备份
5. 把补丁版装回 `/Applications/Navicat Premium 18.app`

完成后启动：

```bash
open -a "/Applications/Navicat Premium 18.app"
```

应直接进入主界面，**无试用弹窗、无过期拦截**。

---

## 4. 手动步骤（想自己来）

```bash
APP="/Applications/Navicat Premium 18.app"
WORK=$(mktemp -d)
ditto "$APP" "$WORK/Navicat Premium 18.app"

# 1) 打补丁
python3 scripts/patch_libcc.py "$WORK/Navicat Premium 18.app/Contents/Frameworks/libcc.dylib"

# 2) 重签名
codesign --force --deep --sign - \
  --entitlements resources/entitlements.plist \
  "$WORK/Navicat Premium 18.app"

# 3) 替换安装（先备份原版）
mv "$APP" "/Applications/Navicat Premium 18.orig.app"
ditto "$WORK/Navicat Premium 18.app" "$APP"
```

---

## 5. 其他脚本

| 脚本 | 作用 |
|---|---|
| `scripts/patch_libcc.py` | 定位 + 打补丁（支持 `--dry-run` 只看是否定位成功） |
| `scripts/build_and_install.sh` | 一键复制 / 打补丁 / 重签 / 安装 |
| `scripts/disable_update.sh` | 关闭 Sparkle 自动更新（防止更新把补丁覆盖掉） |
| `scripts/restore.sh` | 从 `.orig.app` 备份还原原版 |

关闭自动更新（**建议装完就做**）：

```bash
./scripts/disable_update.sh
```

注意：菜单里的「检查更新…」是手动入口，别点。

---

## 6. 注意事项

1. **重签名后 App 不再是官方签名**（ad-hoc），本地正常运行，但不要指望公证/自动更新。
2. **不要更新 App**。Sparkle 更新会下载官方包替换掉补丁版；`disable_update.sh` 只是关掉自动检查。
3. **App 更新/大版本升级后函数偏移会变**：重新跑 `build_and_install.sh` 即可，脚本会自动重新定位。
4. 补丁只改试用判断，**不碰注册状态、不碰数据库配置**，已有的连接、查询、偏好都会保留。
5. "永久"建立在"这个 14 天判断是唯一入口"的前提上；如果某天仍出现过期提示，说明新版本加了第二处校验，
   按 `docs/analysis.md` 的方法再补一处即可。
6. 补丁版重启、开关机后依然有效（补丁写进 `libcc.dylib` 文件里，不是内存补丁）。

---

## 7. 目录结构

```
.
├── README.md
├── LICENSE
├── docs/
│   ├── analysis.md          # 逆向分析过程：怎么找到这个函数的、怎么在新版本里重新定位
│   └── research-notes.md    # 附带研究记录（序列号算法、离线激活流程、注入能力）
├── resources/
│   └── entitlements.plist   # 重签名用的最小 entitlements（实测可用）
└── scripts/
    ├── patch_libcc.py
    ├── build_and_install.sh
    ├── disable_update.sh
    └── restore.sh
```

## 8. License

代码部分 MIT，文档 CC BY 4.0。仅供研究学习，请支持正版软件。
