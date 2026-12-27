#if SAGA_RENDER && canImport(SAGACompiler)
    import SAGACore

    /// A synchronized window's color attachments, owned by the window's state lock.
    struct SAGAWindowBackbuffers {
        struct Lease {
            let id: UInt64
            let texture: SAGAGPUTexture
        }

        private enum Phase: Equatable {
            case available
            case acquired(UInt64)
            case ready(UInt64)
            case submitted(UInt64)

            var unsubmittedID: UInt64? {
                switch self {
                case let .acquired(id), let .ready(id): id
                case .available, .submitted: nil
                }
            }
        }

        private struct Slot {
            var phase = Phase.available
            var texture: SAGAGPUTexture?
            var ticket: SubmissionTicket?
            var discardOnRetirement = false
        }

        private var slots = [Slot(), Slot()]
        private var nextID: UInt64 = 0
        private var latestSlot: Int?

        var pendingTickets: [SubmissionTicket] { slots.compactMap(\.ticket) }

        func hasCapacity(preservingColor: Bool = false) -> Bool {
            availableSlot(preservingColor: preservingColor) != nil
        }

        mutating func acquire(preservingColor: Bool, makeTexture: () -> SAGAGPUTexture?) -> Lease? {
            guard let index = availableSlot(preservingColor: preservingColor),
                let texture = slots[index].texture ?? makeTexture()
            else {
                return nil
            }
            nextID += 1
            slots[index].texture = texture
            slots[index].phase = .acquired(nextID)
            return Lease(id: nextID, texture: texture)
        }

        mutating func markReady(_ id: UInt64) {
            guard let index = index(of: .acquired(id)) else {
                return
            }
            slots[index].phase = .ready(id)
        }

        mutating func takeNextPresentation() -> Lease? {
            var oldest: (index: Int, id: UInt64)?
            for index in slots.indices {
                if let id = slots[index].phase.unsubmittedID, id < (oldest?.id ?? .max) {
                    oldest = (index, id)
                }
            }
            guard let oldest, case .ready = slots[oldest.index].phase,
                let texture = slots[oldest.index].texture
            else {
                return nil
            }
            slots[oldest.index].phase = .submitted(oldest.id)
            latestSlot = oldest.index
            return Lease(id: oldest.id, texture: texture)
        }

        mutating func record(_ ticket: SubmissionTicket, for id: UInt64) {
            guard let index = index(of: .submitted(id)) else {
                return
            }
            slots[index].ticket = ticket
        }

        @discardableResult
        mutating func abandon(_ id: UInt64) -> Bool {
            guard let index = index(of: .acquired(id)) else {
                return false
            }
            slots[index].phase = .available
            return true
        }

        mutating func complete(_ id: UInt64) {
            guard let index = index(of: .submitted(id)) else {
                return
            }
            let texture = slots[index].discardOnRetirement ? nil : slots[index].texture
            slots[index] = Slot(texture: texture)
        }

        /// A submitted attachment remains in its slot until the device stops reading it.
        mutating func invalidate() {
            latestSlot = nil
            for index in slots.indices {
                if case .submitted = slots[index].phase {
                    slots[index].discardOnRetirement = true
                } else {
                    slots[index] = Slot()
                }
            }
        }

        private func index(of phase: Phase) -> Int? {
            slots.firstIndex { $0.phase == phase }
        }

        private func availableSlot(preservingColor: Bool) -> Int? {
            if preservingColor, let latestSlot {
                return slots[latestSlot].phase == .available ? latestSlot : nil
            }
            return slots.firstIndex { $0.phase == .available }
        }
    }
#endif
