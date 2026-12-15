# 逆向分析：14 天试用判断函数

本文记录"怎么找到这个函数"以及"App 更新后怎么重新找到它"。

## 1. 线索：二进制里泄漏的符号字符串

`libcc.dylib` 里保留了 `__PRETTY_FUNCTION__` 风格的字符串，直接暴露了授权模块的源码路径和函数签名：

```
/Users/user/Navicat18/navicatlibs/libcc/src_no_ai/cs_registration_center.cpp
bool CSRegistrationCenter::trialLogic(bool)
bool CSRegistrationCenter::keyLogic(bool)
bool CSRegistrationCenter::subscriptionLogic(bool, bool)
COErrorTicket CSRegistrationCenter::manualActivate(const string &, const string &)
```

这些字符串用来做题眼，再配合动态调试（`sample`）可以定位到具体代码地址。

## 2. 动态定位：试用弹窗出现时的调用栈

启动 App（未激活状态）会弹出「试用提醒」窗口。趁弹窗刚出现时执行：

```bash
sample <pid> 1 -file /tmp/sample.txt
```

主线程栈里可以看到（libcc 加载基址 + 偏移）：

```
CCNavicat::setupContext(bool, bool, vector<string> const&)
  libcc + 0x2F1B294
    libcc + 0x2F11BF0      ← 授权状态判断（返回 bool）
      libcc + 0x2F12634    ← ★ 14 天试用判断函数
        libcc + 0x17AC9BC  （UI 层）
          -[NSApplication runModalForWindow:]
```

其中 `0x2F12634` 就是目标函数。

## 3. 函数逻辑（18.0.6 arm64）

函数签名等价于：

```c
bool trialLogic(bool showDialog);
```

关键片段（位于函数后半段）：

```asm
2f12744: ldr  x8, [x19]          ; vtable
2f12748: ldr  x8, [x8, #0x58]
2f1274c: ...
2f12750: blr  x8                 ; 取"当前时间" -> x21
...
2f12784: add  x8, x0, #0x127000
2f12788: add  x2, x8, #0x500     ; x2 = x0 + 0x127500 = +1,209,600 秒 = 14 天
2f1278c: cmp  x0, x21
2f12790: ccmp x2, x21, #0x8, le
2f12794: cset w22, ge            ; 返回值：now 是否落在 [x0, x0+14天)
2f12798: b.lt 0x2f127b8
2f1279c: tbnz w20, #0x0, 0x2f127d4   ; showDialog == false -> 直接返回
2f127a0: ...
2f127c4: mov  x0, x19
2f127c8: mov  w1, #0x0            ; 参数：是否在试用期
2f127cc: mov  x3, #0x0
2f127d0: blr  x8                  ; 调用 UI 显示「试用提醒」窗口
2f127d4: mov  x0, x22
2f127d8: ... ret
```

即：**先算"是否在 14 天窗口内"，再决定要不要弹提醒窗，最后返回布尔值。**

`0x127500 = 1,209,600 = 14 × 24 × 3600`。

## 4. 补丁选择

把函数入口替换掉：

```asm
mov w0, #1
ret
```

字节（arm64 little-endian）：

```
20 00 80 52   c0 03 5f d6
```

为什么放在入口而不是改比较指令：

- 保证返回值恒为 true（调用方拿到"试用有效"）；
- 函数提前返回，**不会再走到弹窗那一段**，所以试用提醒也一起消失；
- 只覆盖 8 字节，改动最小。

调用方（`0x2F11BF0`）只有一处调用它，并根据返回值决定 App 是否继续进入主界面。

## 5. 新版如何重新定位

脚本 `scripts/patch_libcc.py` 用两个特征自动定位：

**特征 A：函数入口 20 字节（prologue）**

```
ff 03 01 d1   f6 57 01 a9   f4 4f 02 a9   fd 7b 03 a9   fd c3 00 91
```

对应：

```asm
sub  sp, sp, #0x40
stp  x22, x21, [sp, #0x10]
stp  x20, x19, [sp, #0x20]
stp  x29, x30, [sp, #0x30]
add  x29, sp, #0x30
```

**特征 B：14 天常量（函数内部）**

```
08 9c 44 91   02 01 14 91
```

对应：

```asm
add x8, x0, #0x127000
add x2, x8, #0x500
```

定位策略：

1. 先找特征 A（唯一命中 → 直接得到函数地址）；
2. A 命中多个时，用"同一函数体内出现特征 B"筛选；
3. A 找不到（prologue 变了）时，改用特征 B 回扫最近的 `sub sp, sp, #0x40` + 特征 A 组合。

如果哪天 Navicat 把试用天数改了，把 `0x127500` 换成对应秒数即可，
例如 30 天 = `0x278D00`（`0x278000 + 0xD00`），仍是 `add x8, x0, #0x……` 的形式。

## 6. 验证方法

1. 正常启动：改造前会弹「试用提醒」，打补丁后直接进主界面；
2. 连续启动两次，均无弹窗、无过期提示；
3. 检查 `libcc.dylib` 偏移处 8 字节应为 `20008052c0035fd6`。

## 7. 用到的工具

- `otool` / `objdump`（macOS 自带，LLVM 版）反汇编
- `sample`（`/usr/bin/sample`）抓运行中进程调用栈
- `lldb`（可选，配合重签名副本做断点调试）
- 十六进制查看/编辑：任意（脚本用 Python 直接改）


## 8. 18.0.7 的定位情况

用同一套特征（prologue + 14 天常量）自动定位 **18.0.7** 的 `libcc.dylib`：
命中偏移变为 `0x3240CA0`（18.0.6 是 `0x2F12634`），脚本无需改动即可定位成功。

注意：打补丁后**只对 `libcc.dylib` 做 ad-hoc 重签**，不要整包重签，
否则会丢失主程序的 `keychain-access-groups` 等 entitlement，导致保存密码报 `-34018`
（详见 [keychain-entitlement.md](keychain-entitlement.md)）。
