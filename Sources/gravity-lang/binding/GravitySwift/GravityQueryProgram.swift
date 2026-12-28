import CGravity

/// Only a decline may enter the original iterator. Once a host has started
/// applying stores to rows, a failure must never replay the loop.
@_spi(Internal)
public enum GravityQueryResult: Int32 {
    case failed = -1
    case declined = 0
    case finished = 1
}

@_spi(Internal)
public protocol GravityQueryProgramDelegate: GravityVirtualMachineDelegate {
    /// Both values are borrowed for this synchronous VM entry only.
    func executeQuery(_ descriptor: String, on receiver: GSValue) -> GravityQueryResult
}

/// The ordinary VM loop still dispatches both methods and the id getter. Once
/// it has resolved the original bridge descriptors, handle the scalar arguments
/// directly instead of constructing a Swift argument array for every call.
final class GravityQueryIteratorBindings {
    let iterate: UnsafeMutableRawPointer
    let next: UnsafeMutableRawPointer
    let identifier: UnsafeMutableRawPointer
    let invoke: (gravity_value_t, gravity_value_t, Bool) -> gravity_value_t?
    let readID: (gravity_value_t) -> Int?

    init?<Query: GSExportable & AnyObject, Row: GSExportable & AnyObject>(
        machine: GravityVirtualMachine,
        advance: @escaping (Query, Int?) -> Int?,
        fetch: @escaping (Query, Int) -> GSValue,
        id: @escaping (Row) -> Int
    ) {
        guard let query = machine.getClassDescriptor(for: Query.runtimeName),
              let row = machine.getClassDescriptor(for: Row.runtimeName),
              let begin = query.methodDescriptors.first(where: { $0.name == "iterate" && $0.argsCount == 1 }),
              let fetchRow = query.methodDescriptors.first(where: { $0.name == "next" && $0.argsCount == 1 }),
              let property = row.propertyDescripors.first(where: { $0.name == "id" && $0.isReadonly }) else {
            return nil
        }
        // The VM owns the registered descriptors for its entire lifetime.
        iterate = Unmanaged.passUnretained(begin).toOpaque()
        next = Unmanaged.passUnretained(fetchRow).toOpaque()
        identifier = Unmanaged.passUnretained(property).toOpaque()
        invoke = { target, argument, isNext in
            guard let instance = Self.receiver(target, registered: query, as: Query.self) else {
                return nil
            }
            let token: Int?
            if gravity_value_isa_int(argument), let index = Int(exactly: argument.n) {
                token = index
            } else if gravity_value_isa_null(argument) || gravity_value_isa_undefined(argument) {
                token = nil
            } else {
                return nil
            }
            if isNext {
                guard let token else {
                    return nil
                }
                return fetch(instance, token).value
            }
            guard let result = advance(instance, token) else {
                return gravity_value_from_bool(false)
            }
            return gravity_value_from_int(gravity_int_t(result))
        }
        readID = { target in
            Self.receiver(target, registered: row, as: Row.self).map(id)
        }
    }

    private static func receiver<T: AnyObject>(_ target: gravity_value_t, registered: GravityBridgeClassDescriptor, as type: T.Type) -> T? {
        guard gravity_value_isa_instance(target), let actual = gravity_value_getclass(target),
              actual == registered.gClass, actual.pointee.xdata == Unmanaged.passUnretained(registered).toOpaque(),
              let data = gravity_value_xdata(target) else {
            return nil
        }
        return Unmanaged<_ValueBox>.fromOpaque(data).takeUnretainedValue().value as? T
    }

    /// xdata is the Swift VM installed by GravityVirtualMachine.init. It is
    /// borrowed only for this synchronous call into that VM's own delegate.
    static func bindings(in vm: OpaquePointer?) -> GravityQueryIteratorBindings? {
        guard let vm, let owner = gravity_vm_delegate(vm)?.pointee.xdata else {
            return nil
        }
        return Unmanaged<GravityVirtualMachine>.fromOpaque(owner).takeUnretainedValue().queryIterator
    }
}

extension GravityVirtualMachine {
    @_spi(Internal)
    public func bindQueryIterator<Query: GSExportable & AnyObject, Row: GSExportable & AnyObject>(
        advance: @escaping (Query, Int?) -> Int?,
        fetch: @escaping (Query, Int) -> GSValue,
        id: @escaping (Row) -> Int
    ) {
        guard let bindings = GravityQueryIteratorBindings(machine: self, advance: advance, fetch: fetch, id: id),
              let callbacks = gravity_vm_delegate(vmPtr) else {
            return
        }
        queryIterator = bindings
        callbacks.pointee.bridge_execute = { vm, data, context, arguments, count, result in
            if count == 2, let arguments, let binding = GravityQueryIteratorBindings.bindings(in: vm),
               data == binding.iterate || data == binding.next,
               let value = binding.invoke(arguments[0], arguments[1], data == binding.next) {
                return gravity_return_value(vm, value, Int32(result))
            }
            return bridgeExecute(vmPointer: vm, data: data, ctx: context, args: arguments, argsCount: count, rIndex: result)
        }
        callbacks.pointee.bridge_getvalue = { vm, data, target, key, result in
            if let binding = GravityQueryIteratorBindings.bindings(in: vm),
               data == binding.identifier, let identifier = binding.readID(target) {
                return gravity_return_value(vm, gravity_value_from_int(gravity_int_t(identifier)), Int32(result))
            }
            return bridgeGetValue(vmPointer: vm, xdata: data, target: target, key: key, rIndex: result)
        }
    }
}

extension GSValue {
    /// Binding methods on a single instance adds an anonymous subclass and
    /// unbinding can delete a method directly from the original class.
    /// A bound closure can also supply a different receiver at call time.
    @_spi(Internal)
    public func hasOriginalQueryIterator(on className: String) -> Bool {
        guard isInstance, let instance = toGravityInstance,
              let registered = vm.liveBridgeClass(named: className),
              gravity_value_getclass(value) == registered.gClass else {
            return false
        }
        return ["iterate", "next"].allSatisfy { name in
            guard let method = registered.methodDescriptors.first(where: { $0.name == name }),
                  let closure = name.withCString({ gravity_instance_lookup_event(instance, $0) }),
                  closure.pointee.context == nil,
                  let function = closure.pointee.f,
                  function.pointee.tag == EXEC_TYPE_BRIDGED else {
                return false
            }
            return function.pointee.xdata == Unmanaged.passUnretained(method).toOpaque()
        }
    }
}

extension GravityVirtualMachine {
    /// The script can replace an extern class global. Its Swift descriptor
    /// alone does not keep the corresponding C class alive across collections.
    func liveBridgeClass(named name: String) -> GravityBridgeClassDescriptor? {
        let live = getValue(forKey: name)
        guard live.isClass, let registered = getClassDescriptor(for: name),
              let actual = live.toGravityClass, actual == registered.gClass,
              live.xData == Unmanaged.passUnretained(registered).toOpaque() else {
            return nil
        }
        return registered
    }

    /// Matches the VM's ordinary member lookup, including inherited methods.
    /// Check once per loop before running any row. Class tables belong to this
    /// VM and are only borrowed during its synchronous query callback.
    @_spi(Internal)
    public func hasBridgeMember(in names: [String], on className: String) -> Bool {
        guard let registered = liveBridgeClass(named: className)?.gClass else {
            return true
        }
        return names.contains { name in
            name.withCString { key in
                var current: UnsafeMutablePointer<gravity_class_t>? = registered
                while let type = current {
                    if gravity_hash_lookup_cstring(type.pointee.htable, key) != nil {
                        return true
                    }
                    current = type.pointee.superclass
                }
                return false
            }
        }
    }
}

func executeQueryProgram(
    vm: OpaquePointer?,
    receiver: gravity_value_t,
    program: gravity_value_t
) -> Int32 {
    guard let vm, let machine = GravityVirtualMachine.getVM(vm),
          let handler = machine.delegate as? any GravityQueryProgramDelegate else {
        return GravityQueryResult.declined.rawValue
    }
    return handler.executeQuery(
        GSValue(value: program, in: machine).toString,
        on: GSValue(value: receiver, in: machine)
    ).rawValue
}
