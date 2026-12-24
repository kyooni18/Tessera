import Foundation

// Asks the terminal it runs in how wide characters are, and draws frames in it: see docs/terminal-widths.md.

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("TesseraProbe: \(message)\n".utf8))
    exit(1)
}

let arguments = CommandLine.arguments.dropFirst()
switch (arguments.first, arguments.count) {
case ("widths", 2): try measureWidths(to: arguments.last!)
case ("frames", 2): try drawFrames(in: arguments.last!)
default: fail("usage: TesseraProbe widths <output file> | frames <directory>")
}
