import Foundation
import UIKit

class LiquidAPIClient: ObservableObject {
    @Published var isTesting = false
    
    func classifyImage(imagePath: String, prompt: String, apiKey: String, baseURL: String, model: String, securityScopedRootBookmark: Data? = nil) async throws -> String {
        let image = try DatasetManager.withSecurityScopedAccess(bookmarkData: securityScopedRootBookmark) {
            guard let image = UIImage(contentsOfFile: imagePath) else {
                throw NSError(domain: "LiquidAPIClient", code: 400, userInfo: [NSLocalizedDescriptionKey: "Failed to load image from path: \(imagePath)"])
            }
            return image
        }
        return try await classifyImage(image: image, prompt: prompt, apiKey: apiKey, baseURL: baseURL, model: model)
    }
    
    func classifyImage(image: UIImage, prompt: String, apiKey: String, baseURL: String, model: String) async throws -> String {
        guard let pngData = image.pngData() else {
            throw NSError(domain: "LiquidAPIClient", code: 400, userInfo: [NSLocalizedDescriptionKey: "Failed to extract PNG representation of image"])
        }
        
        let base64String = pngData.base64EncodedString()
        let dataURL = "data:image/png;base64,\(base64String)"
        
        var cleanURLStr = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanURLStr.hasSuffix("/chat/completions") {
            if cleanURLStr.hasSuffix("/") {
                cleanURLStr += "chat/completions"
            } else {
                cleanURLStr += "/chat/completions"
            }
        }
        
        guard let url = URL(string: cleanURLStr) else {
            throw NSError(domain: "LiquidAPIClient", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid API Base URL: \(cleanURLStr)"])
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 60
        
        print("LiquidAPIClient: prompt for image (Cloud API user message):\n\(prompt)")
        
        let requestBody: [String: Any] = [
            "model": model,
            "messages": [
                [
                    "role": "user",
                    "content": [
                        [
                            "type": "text",
                            "text": prompt
                        ],
                        [
                            "type": "image_url",
                            "image_url": [
                                "url": dataURL
                            ]
                        ]
                    ]
                ]
            ],
            "max_tokens": 50,
            "temperature": 0.0
        ]
        
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody, options: [])
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NSError(domain: "LiquidAPIClient", code: 500, userInfo: [NSLocalizedDescriptionKey: "Response is not an HTTP response"])
        }
        
        if httpResponse.statusCode != 200 {
            let errorMsg = String(data: data, encoding: .utf8) ?? "Unknown HTTP error \(httpResponse.statusCode)"
            throw NSError(domain: "LiquidAPIClient", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "API returned status \(httpResponse.statusCode): \(errorMsg)"])
        }
        
        guard let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let firstChoice = choices.first,
              let message = firstChoice["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw NSError(domain: "LiquidAPIClient", code: 500, userInfo: [NSLocalizedDescriptionKey: "Failed to parse OpenAI JSON response schema."])
        }
        
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    func testConnection(apiKey: String, baseURL: String, model: String) async -> Result<Bool, Error> {
        var cleanURLStr = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanURLStr.hasSuffix("/chat/completions") {
            if cleanURLStr.hasSuffix("/") {
                cleanURLStr += "chat/completions"
            } else {
                cleanURLStr += "/chat/completions"
            }
        }
        
        guard let url = URL(string: cleanURLStr) else {
            return .failure(NSError(domain: "LiquidAPIClient", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"]))
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 10
        
        let requestBody: [String: Any] = [
            "model": model,
            "messages": [
                [
                    "role": "user",
                    "content": "Hello. Reply with exactly 'OK'."
                ]
            ],
            "max_tokens": 10
        ]
        
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: requestBody, options: [])
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                return .failure(NSError(domain: "LiquidAPIClient", code: 500, userInfo: [NSLocalizedDescriptionKey: "Not an HTTP response"]))
            }
            if httpResponse.statusCode == 200 {
                return .success(true)
            } else {
                let errorMsg = String(data: data, encoding: .utf8) ?? "HTTP error \(httpResponse.statusCode)"
                return .failure(NSError(domain: "LiquidAPIClient", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: errorMsg]))
            }
        } catch {
            return .failure(error)
        }
    }
}
