import AppKit
import AudioToolbox
import CoreAudio
import IOKit.ps

/// Что происходит вокруг: время суток, батарея, музыка. Всё читается без
/// дополнительных разрешений.
final class Surroundings {
    enum DayPart { case night, morning, day }

    struct Battery: Equatable {
        var percent: Int
        var charging: Bool
    }

    private(set) var musicPlaying = false
    private var observers: [NSObjectProtocol] = []

    /// Вызывается, когда музыка начала или перестала играть.
    var onMusicChange: ((Bool) -> Void)?

    init() {
        // Музыка и Spotify сами рассылают состояние плеера всем приложениям.
        let center = DistributedNotificationCenter.default()
        for name in ["com.apple.Music.playerInfo", "com.spotify.client.PlaybackStateChanged"] {
            observers.append(center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] note in
                let state = note.userInfo?["Player State"] as? String
                self?.setMusic(state == "Playing")
            })
        }
    }

    deinit {
        observers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
    }

    private func setMusic(_ playing: Bool) {
        guard playing != musicPlaying else { return }
        musicPlaying = playing
        onMusicChange?(playing)
    }

    var dayPart: DayPart {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 23, 0..<6: return .night
        case 6..<10: return .morning
        default: return .day
        }
    }

    private var lastCPUTicks: (busy: UInt64, total: UInt64)?

    /// Загрузка процессора с прошлого вызова, 0…1 (по счётчикам ядра, без разрешений).
    func cpuUsage() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard ok == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks
        let user = UInt64(t.0), system = UInt64(t.1), idle = UInt64(t.2), nice = UInt64(t.3)
        let busy = user + system + nice, total = busy + idle
        defer { lastCPUTicks = (busy, total) }
        guard let last = lastCPUTicks, total > last.total else { return nil }
        return Double(busy - last.busy) / Double(total - last.total)
    }

    /// Устройство вывода звука: наушники ли это и громкость (0…1, nil — не узнать).
    func audioState() -> (headphones: Bool, volume: Float?, muted: Bool) {
        func get<T>(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector, _ value: inout T,
                    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> Bool {
            var addr = AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
            var size = UInt32(MemoryLayout<T>.size)
            return withUnsafeMutableBytes(of: &value) { buf in
                AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, buf.baseAddress!) == noErr
            }
        }
        var device = AudioObjectID(0)
        guard get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, &device), device != 0 else {
            return (false, nil, false)
        }
        var transport: UInt32 = 0
        _ = get(device, kAudioDevicePropertyTransportType, &transport)
        var source: UInt32 = 0
        let hasSource = get(device, kAudioDevicePropertyDataSource, &source, scope: kAudioDevicePropertyScopeOutput)
        let bluetooth = transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
        let jack = hasSource && source == 0x6864_706E // 'hdpn' — наушники во встроенном разъёме
        var volume: Float32 = 0
        let hasVolume = get(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, &volume, scope: kAudioDevicePropertyScopeOutput)
        var mute: UInt32 = 0
        _ = get(device, kAudioDevicePropertyMute, &mute, scope: kAudioDevicePropertyScopeOutput)
        return (bluetooth || jack, hasVolume ? volume : nil, mute != 0)
    }

    /// Доля свободного места на системном диске, 0…1.
    func diskFreeFraction() -> Double? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]),
              let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity, total > 0 else { return nil }
        return Double(free) / Double(total)
    }

    /// nil — у Mac нет батареи (iMac, Mac mini) или её не удалось прочитать.
    var battery: Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (desc["Type"] as? String) == "InternalBattery",
                  let current = desc["Current Capacity"] as? Int,
                  let max = desc["Max Capacity"] as? Int, max > 0 else { continue }
            let onAC = (desc["Power Source State"] as? String) == "AC Power"
            return Battery(percent: current * 100 / max, charging: onAC)
        }
        return nil
    }
}
