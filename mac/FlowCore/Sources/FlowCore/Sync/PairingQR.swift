#if canImport(CoreImage)
import CoreImage
import CoreImage.CIFilterBuiltins

/// The pairing code as a QR picture, one pixel per square: the screen scales it up.
public enum PairingQR {
    public static func image(for text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }
}
#endif
