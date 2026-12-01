import Foundation
import AppKit
import CoreImage
import SwiftUI

/// Genera códigos QR con CoreImage (CIQRCodeGenerator).
enum QRCode {
    private static let context = CIContext()

    static func image(for text: String, scale: CGFloat = 8) -> NSImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: scaled.extent.width, height: scaled.extent.height))
    }
}

/// QR negro sobre blanco (también en modo oscuro, para que la cámara lo lea bien).
struct QRCodeView: View {
    let text: String
    var side: CGFloat = 150

    var body: some View {
        Group {
            if let image = QRCode.image(for: text) {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "qrcode")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: side, height: side)
        .padding(8)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel("Código QR para vincular el iPhone")
    }
}
