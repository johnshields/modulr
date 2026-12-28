import AVFoundation

final class BeatFXUnit: AUAudioUnit {
    private static let component = AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: code("btfx"),
        componentManufacturer: code("Mdlr"), componentFlags: 0, componentFlagsMask: 0)
    private static let registered: Void = AUAudioUnit.registerSubclass(
        BeatFXUnit.self, as: component, name: "Modulr: Beat FX", version: 1)
    private static let stereo: AVAudioChannelCount = 2
    private static let mostFrames: AUAudioFrameCount = 4096

    static func makeNode() -> AVAudioUnit {
        _ = registered
        return AVAudioUnitEffect(audioComponentDescription: component)
    }

    private static func code(_ text: String) -> OSType {
        text.utf8.reduce(0) { $0 << 8 | OSType($1) }
    }

    // Reached from the render block, which outlives a call to allocateRenderResources.
    private final class Input {
        var buffer: AVAudioPCMBuffer?
        var list: UnsafeMutablePointer<AudioBufferList>?
        var channels: UnsafePointer<UnsafeMutablePointer<Float>>?
        var capacity: AUAudioFrameCount = 0
    }

    let kernel = BeatFXKernel()
    private let input = Input()
    private var inputBusArray: AUAudioUnitBusArray!
    private var outputBusArray: AUAudioUnitBusArray!

    override init(componentDescription: AudioComponentDescription, options: AudioComponentInstantiationOptions = []) throws {
        try super.init(componentDescription: componentDescription, options: options)
        let format = DeckSource.format
        inputBusArray = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [try AUAudioUnitBus(format: format)])
        outputBusArray = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [try AUAudioUnitBus(format: format)])
        maximumFramesToRender = Self.mostFrames
    }

    override var inputBusses: AUAudioUnitBusArray { inputBusArray }
    override var outputBusses: AUAudioUnitBusArray { outputBusArray }

    override func allocateRenderResources() throws {
        let format = outputBusArray[0].format
        guard format.channelCount == Self.stereo, inputBusArray[0].format == format,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: maximumFramesToRender) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
        }
        try super.allocateRenderResources()
        input.buffer = buffer
        input.list = buffer.mutableAudioBufferList
        input.channels = buffer.floatChannelData.map { UnsafePointer($0) }
        input.capacity = buffer.frameCapacity
        kernel.prepare(sampleRate: format.sampleRate)
    }

    override func deallocateRenderResources() {
        super.deallocateRenderResources()
        input.list = nil
        input.channels = nil
        input.capacity = 0
        input.buffer = nil
    }

    override var internalRenderBlock: AUInternalRenderBlock {
        let kernel = kernel
        let input = input
        let channelCount = Int(Self.stereo)
        return { _, timestamp, frameCount, _, outputData, _, pullInput in
            guard let pullInput, let list = input.list, let channels = input.channels else { return kAudioUnitErr_NoConnection }
            guard frameCount <= input.capacity else { return kAudioUnitErr_TooManyFramesToProcess }
            let bytes = frameCount * UInt32(MemoryLayout<Float>.size)
            let pulled = UnsafeMutableAudioBufferListPointer(list)
            // The source may have pointed the list at its own memory on the last pull.
            for channel in 0..<channelCount {
                pulled[channel].mData = UnsafeMutableRawPointer(channels[channel])
                pulled[channel].mDataByteSize = bytes
            }
            var flags = AudioUnitRenderActionFlags()
            let status = pullInput(&flags, timestamp, frameCount, 0, list)
            guard status == noErr else { return status }
            let output = UnsafeMutableAudioBufferListPointer(outputData)
            guard output.count == channelCount else { return kAudioUnitErr_FormatNotSupported }
            for channel in 0..<channelCount {
                if output[channel].mData == nil {
                    output[channel].mData = pulled[channel].mData
                } else if output[channel].mData != pulled[channel].mData, let from = pulled[channel].mData {
                    output[channel].mData?.copyMemory(from: from, byteCount: Int(bytes))
                }
                output[channel].mDataByteSize = bytes
            }
            guard let left = output[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = output[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            kernel.render(Int(frameCount), left, right)
            return noErr
        }
    }
}
