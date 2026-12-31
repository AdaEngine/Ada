//
//  ChangeDetectionable.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 05.12.2025.
//

import AdaUtils

public protocol ChangeDetectionable: Sendable {
    var changeTick: ChangeDetectionTick { get set }

    var isChanged: Bool { get }

    func setChanged()
}

extension ChangeDetectionable {
    @inline(__always)
    public var isAdded: Bool {
        return self.changeTick
            .added?
            .wrappedValue
            .isNewerThan(
                lastTick: self.changeTick.lastTick,
                currentTick: self.changeTick.currentTick
            ) ?? false
    }

    @inline(__always)
    public var isChanged: Bool {
        return self.changeTick.change?
            .wrappedValue
            .isNewerThan(
                lastTick: self.changeTick.lastTick,
                currentTick: self.changeTick.currentTick
            ) ?? false
    }

    @inlinable
    @inline(__always)
    public func setChanged() {
        let tick = self.changeTick
        unsafe tick.rawChange?.pointee = tick.currentTick
        tick.context?.record(tick.entity)
    }
}
