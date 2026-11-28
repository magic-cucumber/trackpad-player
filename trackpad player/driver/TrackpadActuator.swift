import CoreFoundation
import Darwin
import Foundation

// Private API bindings and waveform format adapted from nospeaker (Cody Collier, MIT).
// See the accompanying nospeaker-LICENSE.txt.
nonisolated final class TrackpadActuator {
    private let api: MultitouchFunctions
    private let devices: CFArray
    private let motor: CFTypeRef

    init() throws {
        let api = try MultitouchFunctions.shared.get()
        guard let devices = api.createList()?.takeRetainedValue() else {
            throw ActuatorError.trackpadUnavailable
        }

        for index in 0..<CFArrayGetCount(devices) {
            guard let entry = CFArrayGetValueAtIndex(devices, index) else { continue }
            let device = UnsafeMutableRawPointer(mutating: entry)
            guard api.isBuiltIn(device) else { continue }

            var id: UInt64 = 0
            if api.getID(device, &id) == 0,
                let motor = api.createActuator(id)?.takeRetainedValue(),
                api.openActuator(motor) == 0
            {
                self.api = api
                self.devices = devices
                self.motor = motor
                return
            }
        }
        throw ActuatorError.trackpadUnavailable
    }

    deinit {
        _ = api.closeActuator(motor)
    }

    func play(_ tones: [HapticTone], durationMilliseconds: Double, strength: Float) throws {
        let base: [String: Any] = [
            "Type": "Gaussian",
            "Amplitude": 0.0,
            "DurationMS": durationMilliseconds,
        ]
        let oscillators: [[String: Any]] = tones.map { tone in
            [
                "Type": "Sine",
                "Amplitude": tone.weight,
                "DurationMS": durationMilliseconds,
                "DelayMS": 0.0,
                "FrequencykHz": tone.frequencyHz / 1000,
            ]
        }
        let waveform: [String: Any] = ["BaseWaveform": base, "Tones": oscillators]
        guard let actuation = api.createActuation(waveform as CFDictionary, 0) else {
            throw ActuatorError.actuationUnavailable
        }

        let pointer = Unmanaged.passUnretained(motor).toOpaque()
        _ = api.actuate(actuation, pointer, 0, min(1, max(0, strength)), 0)
        Unmanaged<AnyObject>.fromOpaque(actuation).release()
    }
}

private enum ActuatorError: LocalizedError {
    case frameworkUnavailable
    case trackpadUnavailable
    case actuationUnavailable

    var errorDescription: String? {
        switch self {
        case .frameworkUnavailable: "系统触控板接口不可用。"
        case .trackpadUnavailable: "无法打开内置 Force Touch 触控板。"
        case .actuationUnavailable: "无法生成触控板振动。"
        }
    }
}

private nonisolated struct MultitouchFunctions: Sendable {
    typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    typealias GetID =
        @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt64>) -> Int32
    typealias IsBuiltIn = @convention(c) (UnsafeMutableRawPointer) -> Bool
    typealias CreateActuator = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    typealias ControlActuator = @convention(c) (CFTypeRef) -> Int32
    typealias CreateActuation = @convention(c) (CFDictionary, Int32) -> UnsafeMutableRawPointer?
    typealias Actuate =
        @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UInt32, Float, Float) ->
        Int32

    static let shared = Result { try Self() }

    let createList: CreateList
    let getID: GetID
    let isBuiltIn: IsBuiltIn
    let createActuator: CreateActuator
    let openActuator: ControlActuator
    let closeActuator: ControlActuator
    let createActuation: CreateActuation
    let actuate: Actuate

    private init() throws {
        let framework =
            "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let handle = dlopen(framework, RTLD_NOW) else {
            throw ActuatorError.frameworkUnavailable
        }

        func load<Symbol>(_ name: String) throws -> Symbol {
            guard let address = dlsym(handle, name) else {
                throw ActuatorError.frameworkUnavailable
            }
            return unsafeBitCast(address, to: Symbol.self)
        }

        // Keep the framework loaded across play and pause runs.
        createList = try load("MTDeviceCreateList")
        getID = try load("MTDeviceGetDeviceID")
        isBuiltIn = try load("MTDeviceIsBuiltIn")
        createActuator = try load("MTActuatorCreateFromDeviceID")
        openActuator = try load("MTActuatorOpen")
        closeActuator = try load("MTActuatorClose")
        createActuation = try load("MTActuationCreateFromDictionary")
        actuate = try load("MTActuationActuate")
    }
}
