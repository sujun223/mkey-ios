# M KEY · BMW 手机车钥匙（iOS 验证版 1.0.0）

这一版只为了一件事：**验证「App 直连车上 PhoneAsKey 模块 → 蓝牙开关锁 → 靠近自动解锁」能不能跑通**。
跑通了再加位置、主题打磨、空调车窗等。

---

## 一、这一版有哪些页面

| Tab | 作用 |
| --- | --- |
| 车辆 | 车模、解锁/上锁、尾箱、寻车、靠近解锁开关 |
| 位置 | 占位（后续接地图） |
| **蓝牙** | **验证核心页**：扫设备、连模块、手动发指令、看日志 |
| 我的 | 车辆信息、链路状态、主题 |

> 先把手机连上，再点「车辆」页的解锁按钮。如果「蓝牙」页能连上模块并让车响一下，功能就是通的。

---

## 二、协议实现（来自小程序实测通过的版本）

- GATT：service `6E400001-…`，write `6E400002-…`，notify `6E400003-…`（Nordic UART）
- 认车方式：**只看名字**，`F` + 11 位十六进制，或 `PhoneAsKey_xxxx`（不能靠服务 UUID 认车，耳机也用它）
- 密码：模块名含 `A0BB` → `402552`（尾箱）；含 `F2F8` → `210609`（前挡）
- 帧：`55 AA 2E | 10 | LEN(2B 大端) | trcd | rest | CRC8`，`LEN + 7 = 整帧字节数`
- 握手：`pack(10, 04, 02+密码)` → 回包 `… 04 00 随机码 …`
- 指令：`pack(10, 0A, 02+随机码+子码)`；开锁 `01` / 锁车 `02` / 尾箱 `04` / 寻车 `08`
- CRC8：多项式 `0x07`、初值 0、从下标 3 算到末尾（不是 Dallas 0x31）
- 时序：连上 **立刻**握手（模块只容忍 ~5.6 s 未握手链路）；随机码 **~1.5 s** 过期，发指令前要刷新；写入串行排队
- PKE：备用原厂 ASCII 帧 `OEPKE,1#` / `PKESET,en,unlock,lock` / `PKEGET`，`0D 0A` 结尾

代码位置：

```
MKEY/Core/KDProtocol.swift    帧 / CRC / 密码 / 子码
MKEY/Core/BLEKeyManager.swift 扫描 / 连接 / 握手 / 串行写 / RSSI
MKEY/Core/PkeEngine.swift     信号强度 → 米，滞回去抖，触发解锁上锁
MKEY/Core/AppState.swift      持久化设置、深/浅色按时间切换
```

---

## 三、怎么编译（两条路，选一条）

### 路线 A：有 Mac（最快，10 分钟）

```bash
# 1. 装 XcodeGen（只需一次）
brew install xcodegen

# 2. 在工程根目录（有 project.yml 的那层）
xcodegen generate

# 3. 打开 MKEY.xcodeproj
open MKEY.xcodeproj
```

Xcode 里：选你的 iPhone（真机，别用模拟器，模拟器没有蓝牙）→ Signing 里选自己的 Apple ID / Team → Run。
免费个人签名 7 天过期，过期重装一次即可。

> 免费签名最多同时 3 个 App、7 天有效。真机第一次运行要在 iPhone「设置 → 通用 → VPN与设备管理」里信任证书。

### 路线 B：没有 Mac，用 GitHub Actions 出未签名 ipa

1. 新建一个 GitHub 仓库（Private 也可以），把整个 `MKEY-iOS` 目录里的东西全部上传（含 `.github`）。
2. 仓库页面 → Actions → 左边选 `Build unsigned ipa` → `Run workflow`。
3. 约 6–10 分钟，产物在 run 页面底部 `Artifacts → MKEY-unsigned-ipa`，解压得到 `MKEY-unsigned.ipa`。
4. 用你之前签那几版 MYBMW 包的工具签（AltStore / Sideloadly / 爱思 / TrollStore 都行），Bunld ID 改成 `com.mkey.carkey`，然后装到手机。

> Apple 免费开发者账号也能签这个 ipa；`NSBluetoothAlwaysUsageDescription` 已经在 Info.plist 里写好了，装完打开会正常弹蓝牙授权。

---

## 四、第一次打开怎么验（按顺序，别跳）

1. **授权**：允许蓝牙（点「不允许」后面就没戏了，要去系统设置里改）。
2. 进 **蓝牙** 页 → 点「扫描」。
   - 目标：出现 1–2 个 `Fxxxxxxxxxxx` 名字的设备。
   - 只看到一个、或只看到 `HELLO` 之类，说明另一台模块没被广播到，多等下或下车再扫。
3. 点那个 `F…` 设备 → 看日志出现「拿到随机码 xxxxxx」→ 状态变 **已连接**。
   - 日志若停在「模块没回随机码」，把手机贴近前挡再试，或断开重连。
4. 点 **解锁**。车有反应 → 协议通了，这条主线就成立。
5. 点 **上锁**、**寻车**、**尾箱** 各试一次。
6. 回 **车辆** 页，打开「靠近解锁 / 远离上锁」，把手机带远 15 m 再走回来，看日志里是否自动发了解锁。

---

## 五、已知限制（这一版刻意没做）

- **后台常驻**：Info.plist 已声明 `bluetooth-central`，锁屏后能继续收 RSSI；但 iOS 不会保证一直在跑，长时间不用会被系统挂起，需要靠近时手动打开一次 App。这是系统限制，第三方 App 都逃不掉（原厂 App 也一样，所以它才要 4G 模块兜底）。
- 位置、空调、车窗、里程、电压都是占位/写死的展示值，没有接云端接口。
- 只做了 iPhone（`TARGETED_DEVICE_FAMILY = 1`），iPad 没适配。
- 未接任何联网逻辑，不上传任何数据；所有设置都存在本机 UserDefaults。

---

## 六、下一步（验证通过后再做）

1. 接 4G 模块的云端接口：远程开关锁、定位、里程、电压（需要抓小程序 `api` 的域名和签名）。
2. 安卓版（Kotlin + Jetpack Compose，GATT 逻辑与这里一一对应）。
3. 桌面小组件 / 灵动岛显示锁车状态。