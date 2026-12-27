import Accelerate
import CinderDSP
import CinderCore
import Foundation

/// Third-octave bands from 50 Hz to 20 kHz, clipped at Nyquist.
/// Windowing and transforms run on the meter consumer, never the audio callback.
public final class OutputSpectrum {
    public static let centers: [Int] = [
        50, 63, 80, 100, 125, 160, 200, 250, 315, 400, 500, 630, 800,
        1000, 1250, 1600, 2000, 2500, 3150, 4000, 5000, 6300, 8000, 10000, 12500, 16000, 20000
    ]
    private let logSize: vDSP_Length
    private let setup: FFTSetup
    private let window: [Float]
    private let bandEdges: [Int]
    private let scale: Float
    private var left, right, real, imaginary: [Float]
    private var power: [Float]
    private var requested = false

    init?(rate: Double) {
        guard PlaybackRate.native.contains(rate) else { return nil }
        // Use the largest power of two that fits in one 100 ms display tick.
        let exponent = vDSP_Length(log2(rate / 10))
        let n = 1 << Int(exponent)
        guard n <= CINDER_SPECTRUM_MAX_FRAMES,
              let fft = vDSP_create_fftsetup(exponent, FFTRadix(kFFTRadix2)) else { return nil }
        logSize = exponent
        setup = fft
        var hann = [Float](repeating: 0, count: n)
        vDSP_hann_window(&hann, vDSP_Length(n), Int32(vDSP_HANN_DENORM))
        window = hann
        // Sum positive-frequency power across both channels. Doubling for the
        // negative frequencies cancels the factor of 1/2 for the stereo mean.
        scale = 1 / (Float(n) * vDSP.sumOfSquares(hann))
        let halfBand = pow(2.0, 1.0 / 6)
        let bins = Double(n) / rate
        bandEdges = (Self.centers.map { Double($0) / halfBand } + [20000 * halfBand])
            .map { min(n / 2, Int(ceil($0 * bins))) }
        left = [Float](repeating: 0, count: n)
        right = left
        real = left
        imaginary = left
        power = [Float](repeating: 0, count: n / 2)
    }

    deinit { vDSP_destroy_fftsetup(setup) }

    func read(_ kernel: OpaquePointer) -> [Float]? {
        let available = cinder_spectrum_poll(kernel, &left, &right, UInt32(window.count)) != 0
        defer { requested = true }
        // The first poll after reopening the meter may contain an older window.
        guard requested, available else { return nil }
        var bands = [Float](repeating: 0, count: Self.centers.count)
        accumulate(left, into: &bands)
        accumulate(right, into: &bands)
        return bands.map { min(0, 10 * log10(max(1e-9, $0 * scale))) }
    }

    private func accumulate(_ samples: [Float], into bands: inout [Float]) {
        let n = vDSP_Length(samples.count)
        vDSP_vmul(samples, 1, window, 1, &real, 1, n)
        vDSP_vclr(&imaginary, 1, n)
        real.withUnsafeMutableBufferPointer { r in
            imaginary.withUnsafeMutableBufferPointer { i in
                var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                vDSP_fft_zip(setup, &split, 1, logSize, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &power, 1, n / 2)
            }
        }
        for band in bands.indices {
            let range = bandEdges[band]..<bandEdges[band + 1]
            if !range.isEmpty { bands[band] += vDSP.sum(power[range]) }
        }
    }
}
