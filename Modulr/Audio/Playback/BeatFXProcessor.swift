import AVFoundation
import ModulrDSP
import os

/**
 * BeatFXProcessor
 * The beat effects the system's units cannot make, as one unit on the
 * send. With no effect of its own chosen it passes the send through.
 * An effect that changes the signal itself is sent as its difference
 * from the dry signal, so LEVEL/DEPTH blends from dry to effect.
 */
final class BeatFXProcessor: AUAudioUnit {
    // In the order beatfx.dsp counts them.
    enum Effect: Int32 {
        case flanger, pingPong, trans, pan, sweep, phaser, noise, glitch
    }

    struct Settings: Equatable {
        var effect: Effect?
        var period: Float = 1
    }

    private static let component = AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: code("bfxp"),
        componentManufacturer: code("Mdlr"), componentFlags: 0, componentFlagsMask: 0)
    private static let registered: Void = AUAudioUnit.registerSubclass(
        BeatFXProcessor.self, as: component, name: "Modulr: Beat FX", version: 1)
    private static let stereo = 2
    private static let mostFrames: AUAudioFrameCount = 4096

    static func makeNode() -> AVAudioUnit {
        _ = registered
        return AVAudioUnitEffect(audioComponentDescription: component)
    }

    private static func code(_ text: String) -> OSType {
        text.utf8.reduce(0) { $0 << 8 | OSType($1) }
    }

    // Reached from the render block, which outlives a call to allocateRenderResources.
    private final class Kernel {
        let settings = OSAllocatedUnfairLock(initialState: Settings())
        var buffers: [AVAudioPCMBuffer] = []
        var inputList: UnsafeMutablePointer<AudioBufferList>?
        var input: UnsafePointer<UnsafeMutablePointer<Float>>?
        var wet: UnsafePointer<UnsafeMutablePointer<Float>>?
        var capacity: AUAudioFrameCount = 0
        var effects: OpaquePointer?
        var lastEffect: Effect?
        // The engine can ask for one block more than once; it is worked out once and handed over again.
        var renderedTime: Float64?
    }

    private let kernel = Kernel()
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

    func apply(_ settings: Settings) {
        kernel.settings.withLock { $0 = settings }
    }

    override func allocateRenderResources() throws {
        let format = outputBusArray[0].format
        guard Int(format.channelCount) == Self.stereo, inputBusArray[0].format == format,
              let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: maximumFramesToRender),
              let wet = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: maximumFramesToRender) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
        }
        try super.allocateRenderResources()
        guard let effects = modulr_beatfx_create(Int32(format.sampleRate)) else {
            super.deallocateRenderResources()
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FailedInitialization))
        }
        kernel.buffers = [input, wet]
        kernel.inputList = input.mutableAudioBufferList
        kernel.input = input.floatChannelData.map { UnsafePointer($0) }
        kernel.wet = wet.floatChannelData.map { UnsafePointer($0) }
        kernel.capacity = maximumFramesToRender
        kernel.effects = effects
        kernel.lastEffect = nil
        kernel.renderedTime = nil
    }

    override func deallocateRenderResources() {
        super.deallocateRenderResources()
        kernel.capacity = 0
        kernel.inputList = nil
        kernel.input = nil
        kernel.wet = nil
        kernel.buffers = []
        modulr_beatfx_destroy(kernel.effects)
        kernel.effects = nil
    }

    override var internalRenderBlock: AUInternalRenderBlock {
        let kernel = kernel
        let channels = Self.stereo
        return { _, timestamp, frameCount, _, outputData, _, pullInput in
            guard let pullInput, let list = kernel.inputList, let input = kernel.input, let wet = kernel.wet,
                  let effects = kernel.effects else { return kAudioUnitErr_Uninitialized }
            guard frameCount <= kernel.capacity else { return kAudioUnitErr_TooManyFramesToProcess }
            let output = UnsafeMutableAudioBufferListPointer(outputData)
            guard output.count == channels else { return kAudioUnitErr_FormatNotSupported }
            let frames = Int(frameCount)
            let bytes = frameCount * UInt32(MemoryLayout<Float>.size)
            let time = timestamp.pointee.mFlags.contains(.sampleTimeValid) ? timestamp.pointee.mSampleTime : nil

            if time == nil || time != kernel.renderedTime {
                let pulled = UnsafeMutableAudioBufferListPointer(list)
                // The source may have pointed the list at its own memory on the last pull.
                for channel in 0..<channels {
                    pulled[channel].mData = UnsafeMutableRawPointer(input[channel])
                    pulled[channel].mDataByteSize = bytes
                }
                var flags = AudioUnitRenderActionFlags()
                let status = pullInput(&flags, timestamp, frameCount, 0, list)
                guard status == noErr else { return status }
                guard let left = pulled[0].mData?.assumingMemoryBound(to: Float.self),
                      let right = pulled[1].mData?.assumingMemoryBound(to: Float.self) else { return kAudioUnitErr_NoConnection }
                let settings = kernel.settings.withLock { $0 }
                if let effect = settings.effect {
                    if effect != kernel.lastEffect { modulr_beatfx_reset(effects) }
                    modulr_beatfx_process(effects, effect.rawValue, settings.period, Int32(frameCount),
                                          left, right, wet[0], wet[1])
                } else {
                    wet[0].update(from: left, count: frames)
                    wet[1].update(from: right, count: frames)
                }
                kernel.lastEffect = settings.effect
                kernel.renderedTime = time
            }

            for channel in 0..<channels {
                if let data = output[channel].mData {
                    data.copyMemory(from: wet[channel], byteCount: Int(bytes))
                } else {
                    output[channel].mData = UnsafeMutableRawPointer(wet[channel])
                }
                output[channel].mDataByteSize = bytes
            }
            return noErr
        }
    }
}
