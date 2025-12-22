//
//  S7SchemeInterpreter.swift
//  S7Test
//
//  Created by Rod Schmidt on 12/14/25.
//


import Foundation

class S7SchemeInterpreter {
    private var s7: OpaquePointer?
    
    init() {
        s7 = s7_init()
    }
    
    deinit {
        if let s7 {
            s7_free(s7)
        }
    }
    
    /// Evaluate a Scheme expression and return the result as a String
    func eval(_ code: String) -> String? {
        guard let s7 else { return nil }
        
        let result = s7_eval_c_string(s7, code)
        return getString(from: result)
    }
    
    /// Evaluate a Scheme expression and return the raw s7_pointer
    func evalRaw(_ code: String) -> OpaquePointer? {
        guard let s7 else { return nil }
        return s7_eval_c_string(s7, code)
    }
    
    /// Load a Scheme file
    func loadFile(_ path: String) -> Bool {
        guard let s7 else { return false }

        // s7_load returns #f on error, otherwise returns the last value from the file
        let result = s7_load(s7, path)

        // Check if result is false (error)
        if s7_is_boolean(result) && !s7_boolean(s7, result) {
            print("Load error: could not load file at \(path)")
            return false
        }

        return true
    }

    /// Define a Scheme variable
    func define(_ name: String, value: Any) -> Bool {
        guard let s7 else { return false }
        
        let schemeValue = convertToScheme(value)
        s7_define_variable(s7, name, schemeValue)
        return true
    }
    
    /// Call a Scheme function with arguments
    func call(_ functionName: String, args: [Any] = []) -> String? {
        // Build the call expression
        var expr = "(\(functionName)"
        for arg in args {
            if let str = arg as? String {
                expr += " \"\(str)\""
            } else {
                expr += " \(arg)"
            }
        }
        expr += ")"
        
        return eval(expr)
    }
    
    // MARK: - Type Conversion Helpers
    
    private func getString(from pointer: OpaquePointer?) -> String? {
        guard let s7, let ptr = pointer else { return nil }
        
        if s7_is_string(ptr) {
            if let cString = s7_string(ptr) {
                return String(cString: cString)
            }
        } else {
            // Convert any s7 object to its string representation
            let strPtr = s7_object_to_string(s7, ptr, false)
            if let cString = s7_string(strPtr) {
                return String(cString: cString)
            }
        }
        
        return nil
    }
    
    private func convertToScheme(_ value: Any) -> OpaquePointer? {
        guard let s7 else { return nil }
        
        switch value {
        case let str as String:
            return s7_make_string(s7, str)

        case let int as Int:
            return s7_make_integer(s7, s7_int(int))

        case let double as Double:
            return s7_make_real(s7, double)

        case let bool as Bool:
            return s7_make_boolean(s7, bool)

        default:
            return nil
        }
    }
    
    /// Get an integer result
    func evalInt(_ code: String) -> Int? {
        guard let s7 else { return nil }

        let result = s7_eval_c_string(s7, code)
        if s7_is_integer(result) {
            return Int(s7_integer(result))
        }
        return nil
    }
    
    /// Get a double result
    func evalDouble(_ code: String) -> Double? {
        guard let s7 else { return nil }
        
        let result = s7_eval_c_string(s7, code)
        if s7_is_real(result) {
            return s7_real(result)
        }
        return nil
    }
    
    /// Get a boolean result
    func evalBool(_ code: String) -> Bool? {
        guard let s7 else { return nil }
        
        let result = s7_eval_c_string(s7, code)
        if s7_is_boolean(result) {
            return s7_boolean(s7, result)
        }
        return nil
    }
    
    /// Check if last evaluation resulted in an error
    func hasError() -> Bool {
        guard let s7 else { return false }
        let errorHook = s7_name_to_value(s7, "*error-hook*")
        return errorHook != nil
    }
}

extension S7SchemeInterpreter {
    /// Register a Swift closure as a Scheme function
    func registerSwiftFunction(_ name: String, function: @escaping (S7SchemeInterpreter, [OpaquePointer?]) -> Any?) {
        // Store the Swift function in a global registry
        SwiftFunctionRegistry.shared.register(name: name, function: function, interpreter: self)

        // Create wrapper Scheme code that calls back to Swift
        let wrapperCode = """
        (define (\(name) . args)
          (swift-callback "\(name)" args))
        """

        // First, register the swift-callback handler if not already registered
        if !SwiftFunctionRegistry.shared.hasCallback {
            registerCallbackHandler()
            SwiftFunctionRegistry.shared.hasCallback = true
        }

        // Define the wrapper function
        _ = eval(wrapperCode)
    }

    private func registerCallbackHandler() {
        guard let s7 else { return }

        // Create a C function that handles all Swift callbacks
        let cFunction: @convention(c) (OpaquePointer?, OpaquePointer?) -> OpaquePointer? = { s, args in
            guard let s else { return nil }

            // First argument is the function name (string)
            let nameArg = s7_car(args)
            guard s7_is_string(nameArg), let nameCStr = s7_string(nameArg) else {
                return s7_f(s) // Return #f on error
            }

            let functionName = String(cString: nameCStr)

            // Second argument is the list of actual arguments
            let actualArgs = s7_cadr(args)

            // Convert s7 list to array of pointers
            var schemeArgs: [OpaquePointer?] = []
            var current = actualArgs

            while s7_is_pair(current) {
                schemeArgs.append(s7_car(current))
                current = s7_cdr(current)
            }

            // Call the Swift function
            if let result = SwiftFunctionRegistry.shared.call(name: functionName, args: schemeArgs) {
                // Convert Swift result back to s7
                return SwiftFunctionRegistry.shared.convertToScheme(s, value: result)
            }

            return s7_unspecified(s)
        }

        // Register the callback handler
        let schemeFunc = s7_make_function(s7, "swift-callback", cFunction, 2, 0, false, "Internal Swift callback handler")
        s7_define(s7, s7_rootlet(s7), s7_make_symbol(s7, "swift-callback"), schemeFunc)
    }
}

// Registry to manage Swift functions
private class SwiftFunctionRegistry {
    static let shared = SwiftFunctionRegistry()

    private var functions: [String: (S7SchemeInterpreter, [OpaquePointer?]) -> Any?] = [:]
    private var interpreters: [String: S7SchemeInterpreter] = [:]
    var hasCallback = false

    func register(name: String, function: @escaping (S7SchemeInterpreter, [OpaquePointer?]) -> Any?, interpreter: S7SchemeInterpreter) {
        functions[name] = function
        interpreters[name] = interpreter
    }

    func call(name: String, args: [OpaquePointer?]) -> Any? {
        guard let function = functions[name],
              let interpreter = interpreters[name] else {
            return nil
        }
        return function(interpreter, args)
    }

    func convertToScheme(_ s: OpaquePointer, value: Any?) -> OpaquePointer? {
        guard let value = value else {
            return s7_unspecified(s)
        }

        switch value {
        case let str as String:
            return s7_make_string(s, str)

        case let int as Int:
            return s7_make_integer(s, s7_int(int))

        case let double as Double:
            return s7_make_real(s, double)

        case let bool as Bool:
            return s7_make_boolean(s, bool)

        default:
            return s7_unspecified(s)
        }
    }
}
