#if canImport(Darwin)
import AdaWGSLCompiler
#endif

enum RenderShaderCompilerStack {
    static func run<Value: Sendable>(_ compile: @escaping @Sendable () throws -> Value) throws -> Value {
        #if canImport(Darwin)
        try ShaderCompilerStack.run(compile)
        #else
        try compile()
        #endif
    }
}
