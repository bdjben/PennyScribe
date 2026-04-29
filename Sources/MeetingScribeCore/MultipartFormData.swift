import Foundation

public struct MultipartFormData {
    public struct FinalizedForm {
        public let body: Data
        public let contentType: String
    }

    private let boundary: String
    private var body: Data

    public init(boundary: String = "Boundary-\(UUID().uuidString)") {
        self.boundary = boundary
        self.body = Data()
    }

    public func addingField(name: String, value: String) -> MultipartFormData {
        var copy = self
        copy.body.appendString("--\(boundary)\r\n")
        copy.body.appendString("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
        copy.body.appendString("\(value)\r\n")
        return copy
    }

    public func addingFile(name: String, fileURL: URL, contentType: String) throws -> MultipartFormData {
        var copy = self
        let filename = fileURL.lastPathComponent
        let data = try Data(contentsOf: fileURL)
        copy.body.appendString("--\(boundary)\r\n")
        copy.body.appendString("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n")
        copy.body.appendString("Content-Type: \(contentType)\r\n\r\n")
        copy.body.append(data)
        copy.body.appendString("\r\n")
        return copy
    }

    public func finalized() -> FinalizedForm {
        var finalBody = body
        finalBody.appendString("--\(boundary)--\r\n")
        return FinalizedForm(body: finalBody, contentType: "multipart/form-data; boundary=\(boundary)")
    }
}

extension Data {
    mutating func appendString(_ string: String) {
        append(Data(string.utf8))
    }
}
