import Foundation
@testable import SapocheCore

/// The JavaScriptCore of this computer, for the scripts an iPhone runs in its own: the library of WebKitGTK on Linux
/// (`libjavascriptcoregtk-4.1-0`), which the tests look for while they run, as the app has no use for it. It is told to do
/// without its compiler, which iOS lets no app have.
struct ScriptEngine: @unchecked Sendable {
    private typealias Pointer = OpaquePointer
    private let newContext: @convention(c) (Pointer?) -> Pointer?
    private let releaseContext: @convention(c) (Pointer?) -> Void
    private let newString: @convention(c) (UnsafePointer<CChar>) -> Pointer?
    private let releaseString: @convention(c) (Pointer?) -> Void
    private let evaluate: @convention(c) (Pointer?, Pointer?, Pointer?, Pointer?, Int32, UnsafeMutablePointer<Pointer?>?) -> Pointer?
    private let text: @convention(c) (Pointer?, Pointer?, UnsafeMutablePointer<Pointer?>?) -> Pointer?
    private let mostBytes: @convention(c) (Pointer?) -> Int
    private let copy: @convention(c) (Pointer?, UnsafeMutablePointer<CChar>, Int) -> Int

    /// Nil on a computer that has none.
    static let shared: ScriptEngine? = {
        setenv("JSC_useJIT", "0", 1)
        let names = ["libjavascriptcoregtk-4.1.so.0", "libjavascriptcoregtk-6.0.so.1", "/System/Library/Frameworks/JavaScriptCore.framework/JavaScriptCore"]
        return names.lazy.compactMap { dlopen($0, RTLD_NOW) }.first.flatMap(ScriptEngine.init)
    }()

    private init?(_ library: UnsafeMutableRawPointer) {
        let calls = ["JSGlobalContextCreate", "JSGlobalContextRelease", "JSStringCreateWithUTF8CString", "JSStringRelease", "JSEvaluateScript",
                     "JSValueToStringCopy", "JSStringGetMaximumUTF8CStringSize", "JSStringGetUTF8CString"].compactMap { (name: String) in dlsym(library, name) }
        guard calls.count == 8 else { return nil }
        newContext = unsafeBitCast(calls[0], to: (@convention(c) (Pointer?) -> Pointer?).self)
        releaseContext = unsafeBitCast(calls[1], to: (@convention(c) (Pointer?) -> Void).self)
        newString = unsafeBitCast(calls[2], to: (@convention(c) (UnsafePointer<CChar>) -> Pointer?).self)
        releaseString = unsafeBitCast(calls[3], to: (@convention(c) (Pointer?) -> Void).self)
        evaluate = unsafeBitCast(calls[4], to: (@convention(c) (Pointer?, Pointer?, Pointer?, Pointer?, Int32, UnsafeMutablePointer<Pointer?>?) -> Pointer?).self)
        text = unsafeBitCast(calls[5], to: (@convention(c) (Pointer?, Pointer?, UnsafeMutablePointer<Pointer?>?) -> Pointer?).self)
        mostBytes = unsafeBitCast(calls[6], to: (@convention(c) (Pointer?) -> Int).self)
        copy = unsafeBitCast(calls[7], to: (@convention(c) (Pointer?, UnsafeMutablePointer<CChar>, Int) -> Int).self)
    }

    /// What `Apple/SystemScripts.swift` does on a phone.
    @Sendable func run(_ scripts: [String]) throws -> String {
        let context = newContext(nil)
        defer { releaseContext(context) }
        var last = ""
        for script in scripts {
            let code = newString(script)
            defer { releaseString(code) }
            var problem: Pointer?
            let value = evaluate(context, code, nil, nil, 1, &problem)
            if let problem { throw ScriptFailure(message: string(context, problem)) }
            last = string(context, value)
        }
        return last
    }

    private func string(_ context: Pointer?, _ value: Pointer?) -> String {
        let string = text(context, value, nil)
        defer { releaseString(string) }
        var bytes = [CChar](repeating: 0, count: max(mostBytes(string), 1))
        _ = copy(string, &bytes, bytes.count)
        return String(cString: bytes)
    }
}
