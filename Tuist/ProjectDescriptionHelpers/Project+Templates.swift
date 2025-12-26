import ProjectDescription

public extension Project {
    static func framework(
        name: String,
        destinations: Destinations = [.mac, .iPhone, .iPad],
        deploymentTargets: DeploymentTargets = .multiplatform(iOS: "15.0", macOS: "12.0"),
        sources: SourceFilesList = ["Sources/**"],
        dependencies: [TargetDependency] = []
    ) -> Project {
        Project(
            name: name,
            targets: [
                .target(
                    name: name,
                    destinations: destinations,
                    product: .framework,
                    bundleId: "com.peertalk.\(name.lowercased())",
                    deploymentTargets: deploymentTargets,
                    sources: sources,
                    dependencies: dependencies
                ),
                .target(
                    name: "\(name)Tests",
                    destinations: destinations,
                    product: .unitTests,
                    bundleId: "com.peertalk.\(name.lowercased()).tests",
                    deploymentTargets: deploymentTargets,
                    sources: ["Tests/**"],
                    dependencies: [
                        .target(name: name)
                    ]
                )
            ]
        )
    }
}
