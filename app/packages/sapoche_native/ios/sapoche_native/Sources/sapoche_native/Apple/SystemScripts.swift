import Flutter
import Foundation
import JavaScriptCore

/// What `TvStreams` needs of the phone: the engine that runs its scripts, and the solver the app carries.
enum SystemScripts {
    /// Evaluates [scripts] in order in a context of their own, which has no network and no files, and gives back the last
    /// value as text.
    @Sendable static func evaluate(_ scripts: [String]) throws -> String {
        // The context holds some 200 MB while YouTube's player is taken apart: it goes when this returns
        try autoreleasepool {
            guard let context = JSContext() else { throw ScriptFailure(message: "there is no JavaScriptCore") }
            var last = ""
            for script in scripts {
                let value = context.evaluateScript(script)
                if let problem = context.exception { throw ScriptFailure(message: problem.toString() ?? "a script failed") }
                last = value?.toString() ?? ""
            }
            return last
        }
    }

    /// The text of `assets/solver.js`, which Flutter puts into the app.
    @Sendable static func solver() throws -> String {
        guard let path = Bundle.main.path(forResource: FlutterDartProject.lookupKey(forAsset: "assets/solver.js"), ofType: nil) else {
            throw ScriptFailure(message: "the app has no solver")
        }
        return try String(contentsOfFile: path, encoding: .utf8)
    }
}
