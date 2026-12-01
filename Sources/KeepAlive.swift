import Foundation
import AVFoundation

/// 用静音音轨让 App 在后台不被立刻挂起（配合 Info.plist 的 UIBackgroundModes = audio）。
/// 这是让「任务在后台继续跑」唯一不需要改系统设置的办法。
final class KeepAlive {
    static let shared = KeepAlive()
    private var player: AVAudioPlayer?

    func start() {
        if player != nil { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)

        guard let data = Self.silentWAV(seconds: 1) else { return }
        player = try? AVAudioPlayer(data: data)
        player?.numberOfLoops = -1
        player?.volume = 0
        player?.prepareToPlay()
        player?.play()
    }

    func stop() {
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false)
    }

    /// 生成 1 秒 16-bit 单声道 8kHz 静音 WAV
    private static func silentWAV(seconds: Int) -> Data? {
        let sampleRate = 8000
        let frames = sampleRate * seconds
        let dataSize = frames * 2
        var d = Data()

        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }

        d.append(contentsOf: Array("RIFF".utf8))
        u32(UInt32(36 + dataSize))
        d.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16)
        u16(1)                 // PCM
        u16(1)                 // mono
        u32(UInt32(sampleRate))
        u32(UInt32(sampleRate * 2))
        u16(2)
        u16(16)
        d.append(contentsOf: Array("data".utf8))
        u32(UInt32(dataSize))
        d.append(Data(count: dataSize))
        return d
    }
}
