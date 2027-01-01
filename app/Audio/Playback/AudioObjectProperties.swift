/**
 * AudioObjectProperties
 * Reads Core Audio device properties.
 */

import CoreAudio

extension AudioObjectID {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    func value<T>(_ selector: AudioObjectPropertySelector, initial: T) -> T? {
        var address = Self.address(selector)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutableBytes(of: &value) { bytes in
            AudioObjectGetPropertyData(self, &address, 0, nil, &size, bytes.baseAddress!)
        }
        return status == noErr ? value : nil
    }

    func string(_ selector: AudioObjectPropertySelector) -> String? {
        guard let text = value(selector, initial: Unmanaged<CFString>?.none) else { return nil }
        return text?.takeRetainedValue() as String?
    }
}
