import ProjectDescription
import ProjectDescriptionHelpers

let project = Project.framework(
    name: "PeerTalkSwift",
    destinations: [.mac, .iPhone, .iPad],
    deploymentTargets: .multiplatform(iOS: "15.0", macOS: "12.0")
)
