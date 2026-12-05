import CoreTransferable
import Foundation
import FTPBeamCore
import UniformTypeIdentifiers

struct PaneDragPayload: Codable, Sendable, Transferable {
    let sourceSide: PaneSide
    let items: [FileItem]

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}
