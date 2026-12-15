import Foundation
import CoreBluetooth

/// 直连车上 PhoneAsKey 模块的蓝牙通道
/// - 只认名字：F 开头 12 位十六进制，或 PhoneAsKey_xxxx
/// - 固定 GATT：6E400001 / 6E400002(写) / 6E400003(通知)
/// - 连上立刻握手拿随机码，模块对未握手的链路只容忍约 5.6 秒
final class BLEKeyManager: NSObject, ObservableObject {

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

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var rxBuffer = ""
    private var randkeyTime: Date = .distantPast
    private var writeQueue: [() -> Void] = []
    private var isWriting = false
    private var rssiTimer: Timer?
    private var scanTimer: Timer?
    private var handshaked = false

    private weak var state: AppState?

    // MARK: - 生命周期

    func bind(state: AppState) {
        self.state = state
        if let saved = state.savedDeviceName, !saved.isEmpty {
            connectedName = ""
        }
    }

    func start() {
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
        devices.removeAll()
        phase = .scanning
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        scanTimer?.invalidate()
        scanTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            self?.stopScan()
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
        guard let p = (central.retrievePeripherals(withIdentifiers: [device.id]).first) else {
            log("找不到该设备，重新扫描")
            startScan()
            return
        }
        connect(peripheral: p)
    }

    func connect(peripheral p: CBPeripheral) {
        stopScan()
        if let old = peripheral, old.state != .disconnected {
            central.cancelPeripheralConnection(old)
        }
        peripheral = p
        p.delegate = self
        connectedName = p.name ?? "(无名)"
        phase = .connecting
        handshaked = false
        randkey = ""
        rxBuffer = ""
        log("连接 \(connectedName)")
        central.connect(p, options: nil)
    }

    /// 已知模块（按名字尾巴找历史设备 / 直接扫）
    func connectBest(preferSuffix: String? = nil) {
        if let p = peripheral, p.state == .connected, handshaked { return }
        // 先试系统里已配对/已知的设备
        let known = central.retrieveConnectedPeripherals(withServices: [Self.serviceUUID])
        if let target = known.first(where: { isKeyName($0.name) }) {
            log("系统里已有连接：\(target.name ?? "")")
            connect(peripheral: target)
            return
        }
        startScan(duration: 10)
        _ = preferSuffix
    }

    func disconnect() {
        stopRssiWatch()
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
        // 等随机码
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in
            guard let self else { return }
            if self.randkey.isEmpty {
                self.log("模块没回随机码，重发一次握手")
                self.write(KD.resetFrame(password: pwd))
            } else {
                self.handshaked = true
                self.phase = .ready
                self.startRssiWatch()
            }
        }
    }

    // MARK: - 发指令

    func send(_ command: CarCommand, completion: ((Bool) -> Void)? = nil) {
        guard phase == .ready else {
            log("未连接，先连车")
            completion?(false)
            return
        }
        refreshRandkeyIfNeeded { [weak self] ok in
            guard let self, ok else { completion?(false); return }
            let frame = KD.commandFrame(randkey: self.randkey, sub: command.sub)
            self.log("下发 \(command.title) → \(KD.bytesToHex(frame))")
            self.write(frame)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { completion?(true) }
        }
    }

    /// PKE 开关（原厂私有 ASCII 帧，先按小程序能通的那套发）
    func setPKE(_ on: Bool, unlockRssi: Int, lockRssi: Int) {
        guard phase == .ready else { return }
        let f1 = KD.pkeEnableFrame(on)
        let f2 = KD.pkeSetFrame(enable: on, unlockRssi: unlockRssi, lockRssi: lockRssi)
        log("PKE \(on ? "开" : "关")，阈值 \(unlockRssi)/\(lockRssi)")
        write(f1)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.write(f2) }
    }

    func queryPKE() {
        guard phase == .ready else { return }
        write(KD.pkeGetFrame)
        log("查询 PKE 状态")
    }

    private func refreshRandkeyIfNeeded(_ done: @escaping (Bool) -> Void) {
        if !randkey.isEmpty, Date().timeIntervalSince(randkeyTime) < 1.5 {
            done(true); return
        }
        let pwd = KD.password(forName: peripheral?.name ?? connectedName)
        write(KD.resetFrame(password: pwd))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self else { return }
            done(!self.randkey.isEmpty)
        }
    }

    // MARK: - RSSI

    private func startRssiWatch() {
        stopRssiWatch()
        rssiTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self, let p = self.peripheral, p.state == .connected else { return }
            p.readRSSI()
        }
    }

    private func stopRssiWatch() {
        rssiTimer?.invalidate()
        rssiTimer = nil
    }

    // MARK: - 写入（串行）

    private func write(_ bytes: [UInt8]) {
        writeQueue.append { [weak self] in
            guard let self, let p = self.peripheral, let c = self.writeChar else { return }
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
        // 写入完成回调里会解除 isWriting；给个兜底避免队列卡死
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            if self.isWriting {
                self.isWriting = false
                self.drainQueue()
            }
        }
    }

    // MARK: - 日志

    private func log(_ s: String) {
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
            if state?.pkeEnabled == true {
                connectBest()
            }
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
            devices[idx] = FoundDevice(id: peripheral.identifier, name: name.isEmpty ? devices[idx].name : name,
                                       rssi: RSSI.intValue, isKeyModule: devices[idx].isKeyModule || isKey)
        } else {
            devices.append(FoundDevice(id: peripheral.identifier,
                                       name: name.isEmpty ? "(无名) \(peripheral.identifier.uuidString.suffix(6))" : name,
                                       rssi: RSSI.intValue, isKeyModule: isKey))
        }
        devices.sort { ($0.isKeyModule ? 1 : 0, $0.rssi) > ($1.isKeyModule ? 1 : 0, $1.rssi) }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("已连接，读服务")
        peripheral.discoverServices([Self.serviceUUID])
    }

    func centralManager(_ central: CBCentralManager,
                        didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log("连接失败：\(error?.localizedDescription ?? "未知")")
        phase = .failed
    }

    func centralManager(_ central: CBCentralManager,
                        didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        log("断开：\(error?.localizedDescription ?? "正常断开")")
        phase = .idle
        handshaked = false
        randkey = ""
        stopRssiWatch()
        // 靠近解锁在跑时自动重连
        if state?.pkeEnabled == true {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                self?.connectBest()
            }
        }
    }

    func centralManager(_ central: CBCentralManager,
                        willRestoreState dict: [String: Any]) {
        if let list = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral],
           let p = list.first {
            log("系统恢复后台连接")
            peripheral = p
            p.delegate = self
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
                handshaked = true
                phase = .ready
                log("拿到随机码 \(rk)")
                startRssiWatch()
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
        state?.pkeEngine.update(rssi: rssi)
    }
}