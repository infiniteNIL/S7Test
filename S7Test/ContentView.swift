//
//  ContentView.swift
//  S7Test
//
//  Created by Rod Schmidt on 12/14/25.
//

import SwiftUI

struct ContentView: View {
    let scheme = S7SchemeInterpreter()
    @State var result: String?

    var body: some View {
        VStack {
            Image(systemName: "globe")
                .imageScale(.large)
                .foregroundStyle(.tint)
            Text("Hello, world!")
            Text("result: \(result ?? "nil")")
        }
        .padding()
        .task {
//            result = scheme.eval("(+ 1 2 3)")
            result = scheme.eval(#"(string-append "Hello, " "World!")"#)

            _ = scheme.define("my-name", value: "Rod")
            result = scheme.eval("my-name")

            _ = scheme.eval("""
            (define (factorial n)
              (if (<= n 1)
                  1
                  (* n (factorial (- n 1)))))
            """)

            // Call the function
            result = String(scheme.evalInt("(factorial 5)")!)

            _ = scheme.eval("""
            (define (sum-list lst)
              (if (null? lst)
                  0
                  (+ (car lst) (sum-list (cdr lst)))))
            """)

            result = String(scheme.evalInt("(sum-list '(1 2 3 4 5))")!)

            // Map example
            result = scheme.eval("(map (lambda (x) (* x x)) '(1 2 3 4 5))")

            // Load a Scheme file from bundle
            if let path = Bundle.main.path(forResource: "mylib", ofType: "scm") {
                if scheme.loadFile(path) {
                    print("Loaded mylib.scm successfully")
                }
            }

            // Call a function with arguments
            _ = scheme.eval("""
            (define (greet name)
              (string-append "Hello, " name "!"))
            """)

            if let greeting = scheme.call("greet", args: ["Rod"]) {
                result = greeting
            }

            result = scheme.eval("(square 5)")
            result = scheme.eval("(filter even? '(1 2 3 4 5 6))")  // (2 4 6)

            // Example: Register a Swift function that adds two numbers
            scheme.registerSwiftFunction("swift-add") { interpreter, args in
                guard args.count == 2 else { return nil }

                let a = s7_integer(args[0])
                let b = s7_integer(args[1])

                return Int(a + b)
            }

            // Call from Scheme
            result = scheme.eval("(swift-add 5 10)")  // Returns 15

            // Example: String manipulation
            scheme.registerSwiftFunction("swift-uppercase") { interpreter, args in
                guard args.count == 1,
                      s7_is_string(args[0]),
                      let cStr = s7_string(args[0]) else { return nil }

                let str = String(cString: cStr)
                return str.uppercased()
            }

            result = scheme.eval(#"(swift-uppercase "hello")"#)  // Returns "HELLO"

            // Example: Get device info
            scheme.registerSwiftFunction("device-name") { interpreter, args in
                return UIDevice.current.name
            }

            result = scheme.eval("(device-name)")  // Returns your device name
        }
    }
}

#Preview {
    ContentView()
}
