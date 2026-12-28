import Foundation

@main struct Restore {
    static func main() throws {
        if CommandLine.arguments.dropFirst().first == "hardware" {
            var last:HardwareState?
            defer { last?.restore() }
            while let line = readLine() {
                if line == "finished" { last = nil; return }
                last = try JSONDecoder().decode(HardwareState.self,from:Data(line.utf8))
                try FileHandle.standardOutput.write(contentsOf:Data([1]))
            }
            return
        }
        guard let data = readLine()?.data(using:.utf8) else { return }
        let snapshot = try JSONDecoder().decode(Original.self,from:data)
        FileHandle.standardOutput.write(Data([1]))
        if readLine() != "finished" { snapshot.restore() }
    }
}
