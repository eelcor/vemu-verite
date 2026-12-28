// vrtjtag - doorgeefluik tussen tools/kaart1768.py en de JTAG-brug op de 1768 (fpga1768/jtag_brug.sv).
//
// Opdrachten op stdin, één per regel; antwoorden binair op stdout, meldingen op stderr. Laadt nooit een ontwerp op de kaart.
//   op N ARG        opdracht N met ARG (hex)
//   st N            statuswoord N: 8 bytes terug, big-endian
//   w ADRES AANTAL  daarna AANTAL bytes (veelvoud van 8) naar het geheugen (ADRES hex)
//   f AANTAL        daarna AANTAL bytes (veelvoud van 8) naar de opdrachtrij
//   r ADRES AANTAL  AANTAL bytes (veelvoud van 8) terug uit het geheugen
//   s               antwoordt met één byte zodra alles ervoor klaar is
import Foundation
import FPGAProgrammerKit

func stop(_ t: String) -> Never { FileHandle.standardError.write(Data("fout: \(t)\n".utf8)); exit(1) }

final class Brug {
    let jtag: JTAGEngine
    var huidig: UInt64 = 0
    static let blok = 448                                    // antwoorden moeten ruim in de buffer van de FT232H (1 KB) passen: bij 960 liep hij vast

    init(megahertz: Double) throws {
        guard let kabel = USBBus.blasters().first(where: { $0.isFTDI }) else { stop("geen FT232H gevonden") }
        let link = try MPSSELink(cable: kabel, megahertz: megahertz)
        jtag = JTAGEngine(link: link)
        let keten = try JTAGChain(engine: jtag).detect()
        guard keten.count == 1, keten[0].idcode == 0x02E0_60DD else { stop("verwachtte alleen IDCODE 0x02E060DD in de keten, vond \(keten.map(\.idcodeText))") }
        guard try status(0) == 0x5652_5431_3137_3638 else { stop("het ontwerp verite_1768 staat niet op de kaart") }
        FileHandle.standardError.write(Data(String(format: "brug gevonden, TCK %.1f MHz\n", link.megahertz).utf8))
    }

    func ir(_ x: UInt64) throws { if huidig != x { try jtag.scan(ir: true, Bits.from(x, count: 10), capture: false); huidig = x } }
    func op(_ n: UInt64, _ arg: UInt64) throws { try ir(0x00E); try jtag.scan(ir: false, Bits.from(n << 32 | arg, count: 64), capture: false); try jtag.idle(8) }
    func status(_ n: UInt64) throws -> UInt64 { try op(6, n); return Bits.value(try jtag.scan(ir: false, Bits.from(0, count: 64), capture: true)!) }

    func stuur(_ d: Data) throws { try ir(0x00C); try jtag.streamDR(d); try jtag.idle(8) }

    func lees(_ adres: UInt64, _ aantal: Int) throws -> Data {
        var uit = Data(capacity: aantal)
        while uit.count < aantal {
            try autoreleasepool {                            // anders blijven alle USB-buffers staan en weigert macOS na een tijd nieuwe
                let n = min(Self.blok, aantal - uit.count)
                try op(1, adres + UInt64(uit.count)); try ir(0x00C)
                let b = try jtag.scan(ir: false, [Bool](repeating: false, count: 8 * n), capture: true)!
                for k in 0..<n { var v: UInt8 = 0; for i in 0..<8 where b[8 * k + i] { v |= 1 << i }; uit.append(v) }
            }
        }
        return uit
    }
}

func lees(_ n: Int) -> Data {
    var d = Data()
    while d.count < n { let x = FileHandle.standardInput.readData(ofLength: n - d.count); if x.isEmpty { stop("invoer te kort") }; d.append(x) }
    return d
}
func regel() -> String? {                                    // byte voor byte, want er kunnen binaire gegevens op volgen
    var t: [UInt8] = []
    while true { let x = FileHandle.standardInput.readData(ofLength: 1); guard let c = x.first else { return nil }; if c == 10 { return String(decoding: t, as: UTF8.self) }; t.append(c) }
}

do {
    let brug = try Brug(megahertz: CommandLine.arguments.count > 1 ? Double(CommandLine.arguments[1]) ?? 10 : 10), uit = FileHandle.standardOutput
    while let r = autoreleasepool(invoking: { regel() }) { try autoreleasepool {
        let d = r.split(separator: " ").map(String.init)
        func hex(_ k: Int) -> UInt64 { guard k < d.count, let v = UInt64(d[k], radix: 16) else { stop("verkeerde opdracht: \(r)") }; return v }
        func tel(_ k: Int) -> Int { guard k < d.count, let v = Int(d[k]), v > 0, v % 8 == 0 else { stop("verkeerd aantal: \(r)") }; return v }
        switch d.first {
        case "op": guard d.count == 3, let n = UInt64(d[1]) else { stop("verkeerde opdracht: \(r)") }; try brug.op(n, hex(2))
        case "st": guard d.count == 2, let n = UInt64(d[1]) else { stop("verkeerde opdracht: \(r)") }
            let v = try brug.status(n); uit.write(Data((0..<8).map { UInt8(truncatingIfNeeded: v >> UInt64(56 - 8 * $0)) }))
        case "w": let a = hex(1), x = lees(tel(2)); try brug.op(2, a); try brug.stuur(x)
        case "f": let x = lees(tel(1)); try brug.op(4, 0); try brug.stuur(x)
        case "r": uit.write(try brug.lees(hex(1), tel(2)))
        case "s": uit.write(Data([1]))
        default: stop("onbekende opdracht: \(r)")
        }
    } }
} catch { stop(error.localizedDescription) }
