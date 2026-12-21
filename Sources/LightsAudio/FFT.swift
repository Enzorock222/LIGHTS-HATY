import Foundation

/// FFT radix-2 in puro Swift (portabile su macOS e Linux).
/// Su macOS si potrà sostituire con Accelerate/vDSP per maggiori prestazioni.
struct FFT {
    let size: Int
    private let log2n: Int
    private let cosTable: [Double]
    private let sinTable: [Double]
    private let bitReverse: [Int]
    let window: [Double]

    init(size: Int) {
        precondition(size > 0 && size & (size - 1) == 0, "La dimensione FFT deve essere una potenza di 2")
        self.size = size
        var l = 0
        while (1 << l) < size { l += 1 }
        log2n = l
        cosTable = (0..<(size / 2)).map { cos(-2 * .pi * Double($0) / Double(size)) }
        sinTable = (0..<(size / 2)).map { sin(-2 * .pi * Double($0) / Double(size)) }
        bitReverse = (0..<size).map { i in
            var r = 0, x = i
            for _ in 0..<l { r = (r << 1) | (x & 1); x >>= 1 }
            return r
        }
        window = (0..<size).map { 0.5 - 0.5 * cos(2 * .pi * Double($0) / Double(size)) } // Hann
    }

    /// Spettro di ampiezza (size/2 bin) di un frame reale, con finestra di Hann.
    func magnitudes(_ frame: ArraySlice<Float>) -> [Double] {
        var re = [Double](repeating: 0, count: size)
        var im = [Double](repeating: 0, count: size)
        var i = 0
        for v in frame where i < size {
            re[bitReverse[i]] = Double(v) * window[i]
            i += 1
        }
        var len = 2
        while len <= size {
            let half = len / 2
            let step = size / len
            var start = 0
            while start < size {
                for k in 0..<half {
                    let wr = cosTable[k * step], wi = sinTable[k * step]
                    let a = start + k, b = a + half
                    let tr = re[b] * wr - im[b] * wi
                    let ti = re[b] * wi + im[b] * wr
                    re[b] = re[a] - tr; im[b] = im[a] - ti
                    re[a] += tr; im[a] += ti
                }
                start += len
            }
            len <<= 1
        }
        return (0..<(size / 2)).map { (re[$0] * re[$0] + im[$0] * im[$0]).squareRoot() }
    }
}
