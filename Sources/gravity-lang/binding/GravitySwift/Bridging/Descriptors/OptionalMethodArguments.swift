public extension MethodDescriptor {
    /// Bind up to two raw arguments, preserving omitted arguments as nil.
    /// The VM passes only the arguments supplied by the script for bridged methods.
    static func method<T: _GravityCompitable, R>(
        _ method: @escaping Method2Arg<T, GSValue?, GSValue?, R>,
        named name: String
    ) -> MethodDescriptor {
        MethodDescriptor(name: name, argsCount: 2, isStatic: false) { target, arguments in
            guard let receiver = target?.toObjectOf(T.self) else {
                return nil
            }
            return method(receiver)(arguments.first, arguments.count == 2 ? arguments.last : nil)
        }
    }
}
