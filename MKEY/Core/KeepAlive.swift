import AVFoundation

/// 静音音频保活：App 在后台时 iOS 会把普通进程挂起，
/// 但只要还在播音频，进程就不被冻结，蓝牙监听链能一直跑。
/// 代价：控制中心可能显示“正在播放”，耗电略增。
final class KeepAlive {

    static let shared = KeepAlive()

    private var player: AVAudioPlayer?
    private(set) var running = false

    func start() {
        guard player == nil else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            let p = try AVAudioPlayer(data: Self.silenceWav(seconds: 1))
            p.numberOfLoops = -1
            p.volume = 0
            p.prepareToPlay()
            p.play()
            player = p
            running = true
        } catch {
            player = nil
            running = false
        }
    }

    func stop() {
        player?.stop()
        player = nil
        running = false
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// 现场生成一段静音 WAV（8kHz / 单声道 / 16bit），不占包体
    static func silenceWav(seconds: Int) -> Data {
        let sampleRate = 8000
        let frames = sampleRate * seconds
        let dataSize = frames * 2

        func le32(_ v: Int) -> [UInt8] {
            [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)]
        }
        func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }

        var d = Data()
        d.append(contentsOf: Array("RIFF".utf8))
        d.append(contentsOf: le32(36 + dataSize))
        d.append(contentsOf: Array("WAVEfmt ".utf8))
        d.append(contentsOf: le32(16))
        d.append(contentsOf: le16(1))                  // PCM
        d.append(contentsOf: le16(1))                  // 单声道
        d.append(contentsOf: le32(sampleRate))
        d.append(contentsOf: le32(sampleRate * 2))     // byte rate
        d.append(contentsOf: le16(2))                  // block align
        d.append(contentsOf: le16(16))                 // bits
        d.append(contentsOf: Array("data".utf8))
        d.append(contentsOf: le32(dataSize))
        d.append(Data(count: dataSize))
        return d
    }
}