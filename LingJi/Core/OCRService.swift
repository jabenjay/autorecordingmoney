import Foundation
import UIKit
import Vision

enum OCRError: LocalizedError {
    case invalidBase64
    case invalidImage
    case recognitionFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidBase64: return "截图 Base64 数据无效"
        case .invalidImage: return "无法还原截图图像"
        case .recognitionFailed(let msg): return "OCR 识别失败：\(msg)"
        }
    }
}

enum OCRService {
    /// Decodes a Base64 screenshot in memory (without saving to Photos or Clipboard) and runs Vision OCR.
    static func recognizeText(fromBase64 base64: String) async throws -> String {
        let cleaned = base64
            .replacingOccurrences(of: "data:image/png;base64,", with: "")
            .replacingOccurrences(of: "data:image/jpeg;base64,", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters) else {
            throw OCRError.invalidBase64
        }
        guard let image = UIImage(data: data), let cgImage = image.cgImage else {
            throw OCRError.invalidImage
        }
        return try await recognizeText(from: cgImage)
    }

    static func recognizeText(from cgImage: CGImage) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { req, err in
                if let err {
                    continuation.resume(throwing: OCRError.recognitionFailed(err.localizedDescription))
                    return
                }
                let observations = req.results as? [VNRecognizedTextObservation] ?? []
                // On full-screen portrait phone screenshots, exclude the top ~5.2% status bar band
                // (clock, signal dots, 5G/4G/Wi-Fi, battery %) so status bar OCR noise never enters any pipeline.
                let isPortraitPhoneScreen = Double(cgImage.height) > Double(cgImage.width) * 1.6
                let lines = observations.compactMap { obs -> String? in
                    if isPortraitPhoneScreen && obs.boundingBox.minY >= 0.948 {
                        return nil
                    }
                    return obs.topCandidates(1).first?.string
                }
                continuation.resume(returning: lines.joined(separator: "\n"))
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: OCRError.recognitionFailed(error.localizedDescription))
            }
        }
    }
}
