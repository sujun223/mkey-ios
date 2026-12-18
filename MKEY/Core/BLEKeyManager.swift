import Foundation
import CoreBluetooth

/// 直连车上 PhoneAsKey 模块的蓝牙通道
/// - 只认名字：F 开头 12 位十六进制，或 PhoneAsKey_xxxx
/// - 固定 GATT：6E400001 / 6E400002(写) / 6E400003(通知)
/// - 连上立刻握手拿随机码，模块对未握手的链路只容忍约 5.6 秒
/// - 模块连上就不再广播，所以「列表里看不到」是正常的；重连一律走系统缓存 UUID
final class BLEKeyManager: NSObject, ObservableObject {

    /// 全局唯一：NFC 贴纸 / 快捷指令在 App 没打开时也要能拿到它
    static let shared = BLEKeyManager()

    // MARK: - 状态

    enum Phase: String {
        case idle = "未连接"
        case scanning = "搜索中"
        case connecting = "连接中"
        case ready = "已连接"
        case failed = "连接失败"
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var devices: [FoundDevice] = []
    @Published private(set) var connectedName: String = ""
    @Published private(set) var connectedUUID: UUID?
    @Published private(set) var randkey: String = ""
    @Published private(set) var rssi: Int = -99
    @Published private(set) var lastReply: String = ""
    @Published var logs: [String] = []

    struct FoundDevice: Identifiable, Equatable {
        let id: UUID
        let name: String
        let rssi: Int
        let isKeyModule: Bool
    }

    static let serviceUUID = CBUUID(string: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E")
    static let writeUUID   = CBUUID(string: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E")
    static let notifyUUID  = CBUUID(string: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E")

    private let lastUUIDKey = "mkey.lastKeyUUID"

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var rxBuffer = ""
    private var randkeyTime: Date = .distantPast
    private var writeQueue: [() -> Void] = []
    private var isWriting = false
    private var scanTimer: Timer?
    private var handshakeTimer: Timer?
    private var watchdog: Timer?
    private var reconnectTimer: Timer?
    private var handshaked = false
    /// 自动重连（靠近解锁开着，或用户手动点过连接）
    private var autoReconnect = false
    /// 等连上就要发的指令（用户先点解锁、再等链路）
    private var pendingCommand: CarCommand?
    /// 等随机码回来就立刻发的指令（点下去不等人）
    private var queuedAfterRandkey: CarCommand?
    private var queuedCompletion: ((Bool) -> Void)?
    private var connectingSince: Date?
    /// 断链判定"走远了"，重连后要补发一次上锁
    private var lockOnReconnect = false
    /// 断开那一刻是否处于"已解锁"状态。必须在断开时抄下来：
    /// linkReset() 会清掉 PkeEngine 的解锁状态，12 秒后就不能再问它了
    private var pendingLeaveUnlock = false
    private var lockPendingAt: Date?
    /// 断开代数：短暂抖动重连成功就把计时器作废
    private var disconnectGen = 0

    private weak var state: AppState?

    // MARK: - 生命周期

    func bind(state: AppState) {
        self.state = state
    }

    func start() {
        guard !didStart else { return }
        didStart = true
        let opts: [String: Any] = [
            CBCentralManagerOptionRestoreIdentifierKey: "com.mkey.central",
            CBCentralManagerOptionShowPowerAlertKey: true
        ]
        central = CBCentralManager(delegate: self, queue: .main, options: opts)
    }

    // MARK: - 扫描

    func startScan(duration: TimeInterval = 12) {
        guard central.state == .poweredOn else {
            log("蓝牙不可用：\(central.state.rawValue)")
            return
        }
        // 已连着就别扫了
        if phase == .ready || phase == .connecting {
            log("已经连着模块，不用扫")
            return
        }
        devices.removeAll()
        phase = .scanning
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        scanTimer?.invalidate()
        scanTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            self?.stopScan()
            // 扫不到广播就回头试系统缓存里的老设备
            if self?.phase != .ready { self?.connectKnown() }
        }
        log("开始扫描")
    }

    func stopScan() {
        central?.stopScan()
        scanTimer?.invalidate()
        if phase == .scanning { phase = .idle }
    }

    // MARK: - 连接

    func connect(_ device: FoundDevice) {
        autoReconnect = true
        if let p = central.retrievePeripherals(withIdentifiers: [device.id]).first {
            connect(peripheral: p)
        } else {
            log("系统里没有这个设备，重新扫")
            startScan()
        }
    }

    func connect(peripheral p: CBPeripheral) {
        stopScan()
        if let old = peripheral, old.identifier != p.identifier, old.state != .disconnected {
            central.cancelPeripheralConnection(old)
        }
        peripheral = p
        connectedUUID = p.identifier
        UserDefaults.standard.set(p.identifier.uuidString, forKey: lastUUIDKey)
        p.delegate = self
        connectedName = p.name ?? "(无名)"
        phase = .connecting
        connectingSince = Date()
        if linkStartTime == nil { linkStartTime = Date() }
        handshaked = false
        randkey = ""
        rxBuffer = ""
        isWriting = false
        writeQueue.removeAll()
        log("连接 \(connectedName)")
        central.connect(p, options: nil)
        // 连接超时兜底：5 秒没连上就断开重来（模块只容忍 5.6 秒未握手链路）
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.phase == .connecting else { return }
            self.log("连接超时，0.3 秒后重试")
            if let p = self.peripheral { self.central.cancelPeripheralConnection(p) }
            self.scheduleReconnect(after: 0.3)
        }
    }

    /// 用系统缓存的 UUID 直连（模块不广播也能连）
    func connectKnown() {
        guard central.state == .poweredOn else { return }
        if phase == .ready || phase == .connecting { return }
        var uuid: UUID?
        if let s = UserDefaults.standard.string(forKey: lastUUIDKey) { uuid = UUID(uuidString: s) }
        if uuid == nil {
            // 系统里可能还有已配对的钥匙模块
            let known = central.retrieveConnectedPeripherals(withServices: [Self.serviceUUID])
            if let target = known.first(where: { isKeyName($0.name) }) { uuid = target.identifier }
        }
        guard let id = uuid,
              let p = central.retrievePeripherals(withIdentifiers: [id]).first else {
            log("没有历史模块记录，自动扫描")
            let needScan = (state?.pkeEnabled == true) || pendingCommand != nil
            if needScan, Date().timeIntervalSince(lastAutoScanAt) > 3 {
                lastAutoScanAt = Date()
                startScan(duration: 10)
            }
            return
        }
        autoReconnect = true
        connect(peripheral: p)
    }

    /// 兼容旧调用
    func connectBest(preferSuffix: String? = nil) {
        _ = preferSuffix
        connectKnown()
    }

    func disconnect() {
        autoReconnect = false
        pendingCommand = nil
        reconnectTimer?.invalidate()
        stopRssiWatch()
        handshakeTimer?.invalidate()
        watchdog?.invalidate()
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        phase = .idle
        handshaked = false
        randkey = ""
        connectedName = ""
    }

    // MARK: - 握手

    private func handshake() {
        let name = peripheral?.name ?? connectedName
        let pwd = KD.password(forName: name)
        let frame = KD.resetFrame(password: pwd)
        log("握手（密码 \(pwd)）→ \(KD.bytesToHex(frame))")
        write(frame)
        // 等随机码；1.2 秒没回就再发一次
        handshakeTimer?.invalidate()
        handshakeTimer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: false) { [weak self] _ in
            guard let self else { return }
            if self.randkey.isEmpty {
                self.log("模块没回随机码，重发握手")
                self.write(KD.resetFrame(password: pwd))
                self.handshakeTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: false) { [weak self] _ in
                    guard let self, self.randkey.isEmpty else { return }
                    self.log("握手无响应，重连一次")
                    if let p = self.peripheral { self.central.cancelPeripheralConnection(p) }
                }
            } else {
                self.markReady()
            }
        }
    }

    private func markReady() {
        handshaked = true
        phase = .ready
        // 有指令在等（贴纸/快捷指令冷启动）：先发指令，模块 PKE 设置往后放，
        // 能省掉两三次写入和它们的往返，实测快 0.3~0.5 秒
        let hasPending = pendingCommand != nil
        startRssiWatch()
        if !hasPending { pushModulePKE() }
        if let t = linkStartTime {
            log("链路就绪，用时 \(String(format: "%.2f", Date().timeIntervalSince(t))) 秒")
        }

        // 上次是"断开超过 12 秒"判定走远才重连上的：先确认人没回到车边，再补发上锁
        if lockOnReconnect {
            lockOnReconnect = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self else { return }
                let cur = self.rssi
                let expired = self.lockPendingAt.map { Date().timeIntervalSince($0) > 900 } ?? false
                self.lockPendingAt = nil
                if expired {
                    self.pendingLeaveUnlock = false
                    self.log("离开检测已过期，不再补发上锁")
                    return
                }
                // cur >= 0 表示这一轮还没读到有效信号，不能拿它当"在车边"：
                // 断开已经超过 12 秒或断开前信号就很弱，照发上锁
                if let s = SettingsStore.shared.snapshot(), cur < 0, cur >= PkeEngine.unlockThreshold(s) {
                    self.pendingLeaveUnlock = false
                    self.log("重连后已在车边（\(cur)），不补发上锁")
                    return
                }
                self.log("断开过（\(cur)），补发上锁")
                self.pendingLeaveUnlock = false
                self.state?.pkeEngine.markLocked()
                self.send(.lock)
            }
        }

        // 有排队等着的指令，立刻发（随机码刚到手，正是最"新鲜"的时候）
        if let cmd = pendingCommand {
            pendingCommand = nil
            send(cmd)
            linkStartTime = nil
        }
        if hasPending { pushModulePKE() }
    }

    // MARK: - 贴纸 / 快捷指令触发

    /// NFC 贴纸、快捷指令、mkey:// 链接都走这里：
    /// 不要求 App 在前台，自己把链路拉起来、握手、再发指令
    func triggerFromTag(_ command: CarCommand) {
        start()
        if phase != .ready { linkStartTime = linkStartTime ?? Date() }
        log("贴纸触发 \(command.title)")
        if command == .unlock { UserDefaults.standard.set(true, forKey: "mkey.lastUnlockState") }
        if command == .lock { UserDefaults.standard.set(false, forKey: "mkey.lastUnlockState") }
        send(command)
    }

    /// 一张贴纸来回切：上次是解锁就锁车，上次是锁车就解锁
    func triggerToggle() {
        let unlocked = UserDefaults.standard.bool(forKey: "mkey.lastUnlockState")
        triggerFromTag(unlocked ? .lock : .unlock)
    }

    // MARK: - 发指令

    func send(_ command: CarCommand, completion: ((Bool) -> Void)? = nil) {
        if command == .unlock { pendingLeaveUnlock = false }
        if phase != .ready || !handshaked {
            log("链路没就绪，先连上再发 \(command.title)")
            pendingCommand = command
            autoReconnect = true
            if phase != .connecting { connectKnown() }
            completion?(false)
            return
        }
        // 随机码 1.5 秒就废，趁新鲜直接发
        if !randkey.isEmpty, Date().timeIntervalSince(randkeyTime) < 1.2 {
            fire(command, completion: completion)
        } else {
            // 过期了：发刷新帧，等回包立刻发，不再固定等 0.7 秒
            queuedAfterRandkey = command
            queuedCompletion = completion
            let pwd = KD.password(forName: peripheral?.name ?? connectedName)
            log("随机码过期，刷新后立刻发 \(command.title)")
            write(KD.resetFrame(password: pwd))
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                guard let self, let cmd = self.queuedAfterRandkey else { return }
                self.queuedAfterRandkey = nil
                let c = self.queuedCompletion
                self.queuedCompletion = nil
                self.log("刷新随机码超时，\(cmd.title) 没发出去")
                c?(false)
            }
        }
    }

    /// 真正写指令帧；随机码已经是新的，直接发，回调立刻返回给 UI
    private func fire(_ command: CarCommand, completion: ((Bool) -> Void)?) {
        let frame = KD.commandFrame(randkey: randkey, sub: command.sub)
        log("下发 \(command.title) → \(KD.bytesToHex(frame))")
        write(frame)
        armWatchdog(command)
        completion?(true)
    }

    /// 指令发出后 3 秒没有任何回包 → 认为链路卡住，清队列并重连
    private func armWatchdog(_ command: CarCommand) {
        watchdog?.invalidate()
        let before = lastReply
        watchdog = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] _ in
            guard let self else { return }
            if self.lastReply == before {
                self.log("\(command.title) 无回包，清队列重连")
                self.isWriting = false
                self.writeQueue.removeAll()
                if let p = self.peripheral { self.central.cancelPeripheralConnection(p) }
            }
        }
    }

    /// PKE 开关（原厂私有 ASCII 帧）
    func setPKE(_ on: Bool, unlockRssi: Int, lockRssi: Int) {
        guard phase == .ready else {
            log("没连上，PKE 设置没发")
            return
        }
        let f1 = KD.pkeEnableFrame(on)
        let f2 = KD.pkeSetFrame(enable: on, unlockRssi: unlockRssi, lockRssi: lockRssi)
        log("PKE \(on ? "开" : "关")，阈值 \(unlockRssi)/\(lockRssi)")
        write(f1)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.write(f2) }
        // 下完阈值回读一次，模块认不认这条配置就能在日志里看到
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.queryPKE() }
    }

    /// 把界面上的「5 米解锁 / 12 米上锁」换算成 dBm 下发给模块
    func pushModulePKE() {
        guard let s = SettingsStore.shared.snapshot(), s.pkeEnabled else { return }
        let u = PkeEngine.unlockThreshold(s)
        let l = PkeEngine.lockThreshold(s)
        setPKE(true, unlockRssi: u, lockRssi: l)
    }

    func queryPKE() {
        guard phase == .ready else { return }
        write(KD.pkeGetFrame)
        log("查询 PKE 状态")
    }

    // MARK: - 重连

    private func scheduleReconnect(after delay: TimeInterval = 2) {
        reconnectTimer?.invalidate()
        reconnectTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.reconnectTimer = nil
            guard self.phase != .ready, self.phase != .connecting else { return }
            self.connectKnown()
        }
    }

    // MARK: - RSSI / 保活（事件驱动：读完一次立刻预约下一次，后台被唤醒也能续上）

    private var rssiLoopOn = false
    /// 分档轮询：人在动就 0.4 秒一拍，静止一会儿降到 1.5 秒省电
    private var pollInterval: TimeInterval = 0.4
    private var lastPollRssi = 0
    private var stableSince = Date()
    private var lastAutoScanAt = Date.distantPast
    private var didStart = false
    /// 本次建链开始时间：用来在日志里报"冷启动到发出指令用了多久"
    private var linkStartTime: Date?
    private var readCount = 0
    private var lastWriteAt: Date = .distantPast

    private func startRssiWatch() {
        guard !rssiLoopOn else { return }
        rssiLoopOn = true
        pollInterval = 0.4
        stableSince = Date()
        lastPollRssi = 0
        pollRssi()
    }

    private func stopRssiWatch() {
        rssiLoopOn = false
    }

    private func pollRssi() {
        guard rssiLoopOn, let p = peripheral, p.state == .connected else { return }
        p.readRSSI()
        // 有人动就 0.4 秒一拍（两拍 0.8 秒），静止后放慢，省电不牺牲灵敏度
        DispatchQueue.main.asyncAfter(deadline: .now() + pollInterval) { [weak self] in
            self?.pollRssi()
        }
    }

    // MARK: - 写入（串行）

    private func write(_ bytes: [UInt8]) {
        lastWriteAt = Date()
        writeQueue.append { [weak self] in
            guard let self, let p = self.peripheral, let c = self.writeChar, p.state == .connected else { return }
            let data = Data(bytes)
            let type: CBCharacteristicWriteType = c.properties.contains(.write) ? .withResponse : .withoutResponse
            p.writeValue(data, for: c, type: type)
            self.isWriting = true
        }
        drainQueue()
    }

    private func drainQueue() {
        guard !isWriting, !writeQueue.isEmpty else { return }
        let job = writeQueue.removeFirst()
        job()
        // 兜底：写入回调没来也要继续走
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            if self.isWriting {
                self.isWriting = false
                self.drainQueue()
            }
        }
    }

    // MARK: - 日志

    func log(_ s: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        let line = "\(f.string(from: Date()))  \(s)"
        logs.append(line)
        if logs.count > 300 { logs.removeFirst(logs.count - 300) }
        print("[MKEY] \(line)")
    }

    // MARK: - 名字判断

    private func isKeyName(_ name: String?) -> Bool {
        guard let n = name, !n.isEmpty else { return false }
        let up = n.uppercased()
        if up.hasPrefix("PHONEASKEY") { return true }
        if up.count == 12, up.hasPrefix("F"), up.allSatisfy({ $0.isHexDigit }) { return true }
        return false
    }
}

// MARK: - CBCentralManagerDelegate

extension BLEKeyManager: CBCentralManagerDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            log("蓝牙就绪")
            if state?.pkeEnabled == true { autoReconnect = true }
            if autoReconnect { connectKnown() }
        case .poweredOff:
            log("蓝牙已关闭")
            phase = .idle
        case .unauthorized:
            log("没有蓝牙权限，去设置里打开")
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = advName ?? peripheral.name ?? ""
        let isKey = isKeyName(name) || isKeyName(peripheral.name)

        if let idx = devices.firstIndex(where: { $0.id == peripheral.identifier }) {
            devices[idx] = FoundDevice(id: peripheral.identifier,
                                       name: name.isEmpty ? devices[idx].name : name,
                                       rssi: RSSI.intValue,
                                       isKeyModule: devices[idx].isKeyModule || isKey)
        } else {
            devices.append(FoundDevice(id: peripheral.identifier,
                                       name: name.isEmpty ? "(无名) \(peripheral.identifier.uuidString.suffix(6))" : name,
                                       rssi: RSSI.intValue, isKeyModule: isKey))
        }
        devices.sort { ($0.isKeyModule ? 1 : 0, $0.rssi) > ($1.isKeyModule ? 1 : 0, $1.rssi) }

        // 扫到钥匙模块就自动连（靠近解锁 / 用户点过解锁）
        if isKey, autoReconnect, phase != .ready, phase != .connecting, RSSI.intValue > -95 {
            log("扫到 \(name)，自动连接")
            connect(peripheral: peripheral)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("已连接，读服务")
        disconnectGen += 1
        state?.pkeEngine.linkReset()
        connectingSince = nil
        peripheral.discoverServices([Self.serviceUUID])
    }

    func centralManager(_ central: CBCentralManager,
                        didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log("连接失败：\(error?.localizedDescription ?? "未知")")
        phase = .failed
        connectingSince = nil
        if autoReconnect { scheduleReconnect(after: 0.3) }
    }

    func centralManager(_ central: CBCentralManager,
                        didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        log("断开：\(error?.localizedDescription ?? "正常断开")")

        // 断链本身就是"走远了"的证据。两种处理：
        // 1. 断开前信号已经很弱 —— 立刻认为离开，重连后补发上锁
        // 2. 开着「走远断开就上锁」—— 断开满 12 秒还没回来，也判定离开
        //    （几秒的抖动重连会走 didConnect 把计时作废，不会误锁）
        let wasUnlocked = (state?.pkeEngine.wasUnlocked ?? false)
            || (state?.pkeEngine.unlockedRecently ?? false)
        let snapshot = SettingsStore.shared.snapshot()
        if let s = snapshot, s.pkeEnabled, wasUnlocked {
            let signalWasWeak = rssi <= PkeEngine.unlockThreshold(s) - 3
            if signalWasWeak {
                lockOnReconnect = true
                lockPendingAt = Date()
                log("断开时信号已弱，重连后补发上锁")
            }
            if s.lockOnDisconnect {
                pendingLeaveUnlock = true
                lockPendingAt = Date()
                disconnectGen += 1
                let gen = disconnectGen
                DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
                    guard let self, self.disconnectGen == gen,
                          self.phase != .ready,
                          SettingsStore.shared.snapshot()?.pkeEnabled == true,
                          self.pendingLeaveUnlock else { return }
                    self.lockOnReconnect = true
                    self.lockPendingAt = Date()
                    self.log("蓝牙断开超过 12 秒（走远），重连后立刻上锁")
                }
            }
        }

        // 断开就清空判定窗口：重连后从头攒样本，别让断链前的弱信号留下来坑人
        state?.pkeEngine.linkReset()
        phase = .idle
        handshaked = false
        randkey = ""
        connectingSince = nil
        isWriting = false
        writeQueue.removeAll()
        stopRssiWatch()
        handshakeTimer?.invalidate()
        watchdog?.invalidate()
        if state?.pkeEnabled == true { autoReconnect = true }
        // 模块被别的设备抢着连时会来回抖，重试要快，别等半秒以上
        if autoReconnect { scheduleReconnect(after: 0.3) }
    }

    func centralManager(_ central: CBCentralManager,
                        willRestoreState dict: [String: Any]) {
        if let list = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral],
           let p = list.first {
            log("系统恢复后台连接")
            autoReconnect = true
            connect(peripheral: p)
        }
    }
}

// MARK: - CBPeripheralDelegate

extension BLEKeyManager: CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        for s in services where s.uuid == Self.serviceUUID {
            peripheral.discoverCharacteristics([Self.writeUUID, Self.notifyUUID], for: s)
        }
        if services.isEmpty { log("没读到服务，模块可能刚被别的 App 占用") }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let chars = service.characteristics else { return }
        for c in chars {
            if c.uuid == Self.writeUUID { writeChar = c }
            if c.uuid == Self.notifyUUID {
                notifyChar = c
                peripheral.setNotifyValue(true, for: c)
            }
        }
        guard writeChar != nil else {
            log("没找到可写特征值")
            return
        }
        // 连上立刻握手：模块只容忍约 5.6 秒未握手链路
        handshake()
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        // 模块对 PKESET / OEPKE / PKEGET 这类 ASCII 指令的回包也走同一个通道。
        // 十六进制协议帧以 0x55 开头；其它能按 UTF-8 读成可打印字符的，都当模块原文记下来，
        // 这样"模块到底理不理这几条指令"在「蓝牙」页能一眼看出
        if data.first != 0x55, let txt = String(data: data, encoding: .utf8) {
            let clean = txt.trimmingCharacters(in: .whitespacesAndNewlines)
            let printable = !clean.isEmpty && clean.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0.isPunctuation || $0 == "," || $0 == "#") }
            if printable { log("模块原文：" + clean) } else { log("模块回包(非文本) " + KD.bytesToHex([UInt8](data))) }
        }
        let hex = KD.bytesToHex([UInt8](data))
        rxBuffer += hex.uppercased()
        var frames: [String] = []
        while true {
            guard let r = rxBuffer.range(of: "55AA") else {
                if rxBuffer.count > 2 { rxBuffer = String(rxBuffer.suffix(2)) }
                break
            }
            if r.lowerBound != rxBuffer.startIndex { rxBuffer = String(rxBuffer[r.lowerBound...]) }
            let total = KD.frameLength(rxBuffer) * 2
            if total == 0 { rxBuffer = String(rxBuffer.dropFirst(2)); continue }
            if rxBuffer.count < total { break }
            frames.append(String(rxBuffer.prefix(total)))
            rxBuffer = String(rxBuffer.dropFirst(total))
        }
        for f in frames {
            lastReply = f
            guard let reply = KD.parse(f) else { continue }
            if let rk = reply.randkey {
                randkey = rk
                randkeyTime = Date()
                if !handshaked { markReady() } else { startRssiWatch() }
                log("拿到随机码 \(rk)")
                // 有排队的指令：随机码刚落地，立刻发出去
                if let cmd = queuedAfterRandkey {
                    queuedAfterRandkey = nil
                    let c = queuedCompletion
                    queuedCompletion = nil
                    fire(cmd, completion: c)
                }
            } else {
                log("回包 cmd=\(reply.cmd) trcd=\(reply.trcd) msg=\(reply.msg)")
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        isWriting = false
        if let e = error { log("写入出错：\(e.localizedDescription)") }
        drainQueue()
    }

    func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        rssi = RSSI.intValue
        // 只降一档、而且门槛放低：上一版静止 30 秒就降到 1.5 秒，
        // 站在车边信号本来就不怎么变，结果每拍 1.5 秒，解锁要等 5~8 秒
        if lastPollRssi != 0, abs(rssi - lastPollRssi) >= 2 {
            pollInterval = 0.4
            stableSince = Date()
        } else if Date().timeIntervalSince(stableSince) > 90 {
            pollInterval = 0.8
        }
        lastPollRssi = rssi
        state?.pkeEngine.update(rssi: rssi)
        if readCount % 5 == 0, let e = state?.pkeEngine {
            log("PKE \(rssi) dBm / \(String(format: "%.1f", e.meters)) m / \(e.stateText)")
        }
        // 每 6 拍（约 6 秒）发一次保活帧：既满足模块 12 秒空闲上限，
        // 又制造一次 BLE 回包把后台的 App 叫醒，让信号链继续跑
        readCount += 1
        if readCount % 6 == 0, phase == .ready, Date().timeIntervalSince(lastWriteAt) > 5 {
            let pwd = KD.password(forName: peripheral.name ?? connectedName)
            write(KD.resetFrame(password: pwd))
        }
    }
}