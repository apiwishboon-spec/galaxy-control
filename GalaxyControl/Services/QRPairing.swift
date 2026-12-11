import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import AppKit

struct QRPairingSession: Sendable {
    var serviceName: String = ""
    var password: String = ""
    var payload: String = ""
    var imageData: Data?
    var isActive: Bool = false
    var status: String = "Generate a QR code, then scan it from Wireless debugging on your phone."

    static func make() -> QRPairingSession {
        let suffix = String(UUID().uuidString.prefix(8)).lowercased()
        let serviceName = "galaxy-\(suffix)"
        let password = String((0..<8).compactMap { _ in "abcdefghijkmnopqrstuvwxyz23456789".randomElement() })
        let payload = "WIFI:T:ADB;S:\(serviceName);P:\(password);;"
        return QRPairingSession(
            serviceName: serviceName,
            password: password,
            payload: payload,
            imageData: makeQRPNG(from: payload),
            isActive: true,
            status: "Waiting for your phone to scan this code…"
        )
    }

    mutating func reset(message: String = "Generate a QR code, then scan it from Wireless debugging on your phone.") {
        serviceName = ""
        password = ""
        payload = ""
        imageData = nil
        isActive = false
        status = message
    }

    private static func makeQRPNG(from string: String) -> Data? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        // Scale up sharply for crisp rendering.
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        return rep.representation(using: .png, properties: [:])
    }
}
