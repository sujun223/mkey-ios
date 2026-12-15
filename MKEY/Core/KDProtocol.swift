import Foundation

/// KD01 蓝牙钥匙协议（从 App 的 BleKD01 还原 + 小程序实测验证过）
///
/// 握手（拿随机码）：
///   55 AA 2E | 10 | LEN(2B) | 04 | 02 | 密码(3B) | CRC8      LEN = 2 + 3
/// 回包：
///   55 AA xx | 10 | LEN | 04 | 00 | 随机码 | CRC8            第 3 字节常是 6E
/// 指令：
///   55 AA 2E | 10 | LEN | 0A | 02 | 随机码 | 子码 | CRC8       LEN = 2 + 3 + 1
///   子码：开锁 01 / 锁车 02 / 尾箱 04 / 寻车 08
/// CRC8：多项式 0x07、初值 0，从第 4 个字节（下标 3）算到末尾
enum KD {

    // MARK: - CRC

    static let crcTable: [UInt8] = (0..<256).map { i -> UInt8 in
        var c = UInt8(truncatingIfNeeded: i)
        for _ in 0..<8 {
            c = (c & 0x80) != 0 ? ((c << 1) ^ 0x07) : (c << 1)
        }
        return c
    }

    static func crc8(_ bytes: [UInt8], from: Int) -> UInt8 {
        guard from < bytes.count else { return 0 }
        var c: UInt8 = 0
        for i in from..<bytes.count {
            c = crcTable[Int(c ^ bytes[i])]
        }
        return c
    }

    // MARK: - 编解码

    static func hexToBytes(_ s: String) -> [UInt8] {
        let clean = s.filter { $0.isHexDigit }
        var out: [UInt8] = []
        var i = clean.startIndex
        while i < clean.endIndex {
            let j = clean.index(i, offsetBy: 2, limitedBy: clean.endIndex) ?? clean.endIndex
            if let b = UInt8(clean[i..<j], radix: 16) { out.append(b) }
            i = j
        }
        return out
    }

    static func bytesToHex(_ b: [UInt8]) -> String {
        b.map { String(format: "%02X", $0) }.joined()
    }

    /// 55AA2E + cmd + LEN(2B) + trcd + rest + CRC8
    static func pack(cmd: String, trcd: String, rest: String) -> [UInt8] {
        let body = trcd + rest
        let len = body.count / 2
        let head = "55AA2E" + cmd + String(format: "%04X", len) + body
        var bytes = hexToBytes(head)
        bytes.append(crc8(bytes, from: 3))
        return bytes
    }

    // MARK: - 帧

    /// 钥匙密码（模块名尾巴 → 云端 btkey 前 6 位）
    static func password(forName name: String?) -> String {
        let up = (name ?? "").uppercased()
        if up.contains("A0BB") { return "402552" }
        if up.contains("F2F8") { return "210609" }
        return "000000"
    }

    /// 握手帧：拿随机码
    static func resetFrame(password: String) -> [UInt8] {
        pack(cmd: "10", trcd: "04", rest: "02" + password)
    }

    /// 控车帧
    static func commandFrame(randkey: String, sub: String) -> [UInt8] {
        pack(cmd: "10", trcd: "0A", rest: "02" + randkey + sub)
    }

    /// PKE 相关是 ASCII 帧（跟小程序/原厂一致）
    static func asciiFrame(_ text: String) -> [UInt8] {
        Array(text.utf8) + [0x0D, 0x0A]
    }

    static func pkeSetFrame(enable: Bool, unlockRssi: Int, lockRssi: Int) -> [UInt8] {
        asciiFrame("PKESET,\(enable ? 1 : 0),\(unlockRssi),\(lockRssi)")
    }

    static let pkeGetFrame = asciiFrame("PKEGET")
    static func pkeEnableFrame(_ on: Bool) -> [UInt8] { asciiFrame(on ? "OEPKE,1#" : "OEPKE,0#") }

    // MARK: - 回包解析

    struct Reply {
        let raw: String
        let cmd: String
        let trcd: String
        let mode: String
        let msg: String
        let crcOK: Bool

        var isRandkey: Bool {
            cmd == "10" && trcd == "04" && mode == "00" && msg.count >= 6
        }
        var randkey: String? { isRandkey ? msg : nil }
    }

    static func parse(_ hex: String) -> Reply? {
        let s = hex.uppercased().filter { $0.isHexDigit }
        guard s.count >= 16, s.hasPrefix("55AA") else { return nil }
        func sub(_ a: Int, _ b: Int) -> String {
            let st = s.index(s.startIndex, offsetBy: a)
            let en = s.index(s.startIndex, offsetBy: b)
            return String(s[st..<en])
        }
        let trsq = sub(4, 6), cmd = sub(6, 8), len = sub(8, 12)
        let trcd = sub(12, 14), mode = sub(14, 16)
        let msg = s.count > 16 ? sub(16, s.count - 2) : ""
        _ = trsq; _ = len
        let b = hexToBytes(s)
        var crcOK = false
        if b.count > 4 {
            crcOK = crc8(Array(b[3..<(b.count - 1)]), from: 0) == b[b.count - 1]
        }
        return Reply(raw: s, cmd: cmd, trcd: trcd, mode: mode, msg: msg, crcOK: crcOK)
    }

    /// 一帧总字节数 = LEN + 7
    static func frameLength(_ hex: String) -> Int {
        let s = hex.uppercased()
        guard s.count >= 12 else { return 0 }
        let st = s.index(s.startIndex, offsetBy: 8)
        let en = s.index(s.startIndex, offsetBy: 12)
        guard let n = Int(s[st..<en], radix: 16), n > 0 else { return 0 }
        return n + 7
    }
}

/// 控车指令
enum CarCommand: String, CaseIterable, Identifiable {
    case unlock = "303115"
    case lock = "303110"
    case trunk = "303130"
    case find = "303101"

    var id: String { rawValue }

    var sub: String {
        switch self {
        case .unlock: return "01"
        case .lock: return "02"
        case .trunk: return "04"
        case .find: return "08"
        }
    }

    var title: String {
        switch self {
        case .unlock: return "解锁"
        case .lock: return "上锁"
        case .trunk: return "尾箱"
        case .find: return "寻车"
        }
    }
}