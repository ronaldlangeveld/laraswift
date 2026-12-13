#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import Foundation
import LaraswiftClock
import LaraswiftConfig
import LaraswiftConsole
import LaraswiftEncryption
import LaraswiftEnv
import LaraswiftErrorHandling
import LaraswiftHashing
import LaraswiftHttp
import LaraswiftKernel
import LaraswiftLeafViews
import LaraswiftMiddleware
import LaraswiftRouting
import LaraswiftSession
import LaraswiftUrls
import LaraswiftValidation
import LaraswiftViews
import LaraswiftWebMiddleware

/// Runs the app from the command line, as laravel.Run.
public func run(_ options: Options) async -> Never {
    let code = await runMain(options, commandLine: CommandLine.arguments)
    exit(code)
}

/// The LeafKit view engine factory.
public func leafViewEngine() -> ViewEngineFactory {
    { directories, cache, helpers in
        LeafViewEngine(directories: directories, cache: cache, helpers: helpers)
    }
}

/// Returns options with the Leaf view engine when options have no view engine.
func withDefaultViewEngine(_ options: Options) -> Options {
    var options = options
    if options.viewEngine == nil {
        options.viewEngine = leafViewEngine()
    }
    return options
}

/// Runs App.main with the default view engine and the command line without the program name.
/// `run` exits with the code that this function returns.
func runMain(_ options: Options, commandLine: [String]) async -> Int32 {
    await App.main(withDefaultViewEngine(options), arguments: Array(commandLine.dropFirst()))
}
