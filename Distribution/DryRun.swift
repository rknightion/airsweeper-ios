import Foundation

// Validate the tracked inputs without resolving the optional local include or running Xcode.
func require(_ condition: Bool, _ message: String) {
  guard condition else {
    print("Distribution check failed: \(message)")
    exit(1)
  }
}

let config = "App/Version.xcconfig"
let lines = try String(contentsOfFile: config, encoding: .utf8).split(separator: "\n")
require(
  lines.count == 3 && lines.first == "#include? \"Signing.local.xcconfig\"",
  "expected optional signing settings followed by the two version settings")

func setting(_ name: String, in line: Substring) -> String {
  let prefix = "\(name) = "
  require(line.hasPrefix(prefix), "missing \(name)")
  return String(line.dropFirst(prefix.count))
}

let version = setting("MARKETING_VERSION", in: lines[1])
let build = setting("CURRENT_PROJECT_VERSION", in: lines[2])
require(version.wholeMatch(of: /[0-9]+(\.[0-9]+){1,2}/) != nil, "expected major.minor[.patch]")
require(build.wholeMatch(of: /[1-9][0-9]*/) != nil, "expected a positive build number")

let info = try Data(contentsOf: URL(fileURLWithPath: "App/Info.plist"))
let plist = try PropertyListSerialization.propertyList(from: info, format: nil) as? [String: Any]
for (key, setting) in [
  "CFBundleShortVersionString": "MARKETING_VERSION",
  "CFBundleVersion": "CURRENT_PROJECT_VERSION",
  "CFBundleIdentifier": "PRODUCT_BUNDLE_IDENTIFIER",
] {
  require(plist?[key] as? String == "$(\(setting))", "\(key) must use \(setting)")
}

// Keep the export plan in memory. Never pass these arguments to a process.
let team = "EXAMPLE123"
let bundle = "org.example.airsweeper"
let options: [String: Any] = [
  "method": "app-store-connect",
  "destination": "upload",
  "manageAppVersionAndBuildNumber": false,
  "teamID": team,
  "signingStyle": "manual",
  "provisioningProfiles": [bundle: "Example profile"],
]
require(PropertyListSerialization.propertyList(options, isValidFor: .xml), "invalid export plist")
let archive = "<private>/Airsweeper.xcarchive"
let steps = [
  [
    "xcodebuild", "archive", "-project", "App/Airsweeper.xcodeproj", "-scheme", "Airsweeper",
    "-configuration", "Release", "-destination", "generic/platform=iOS", "-archivePath", archive,
    "DEVELOPMENT_TEAM=\(team)", "PRODUCT_BUNDLE_IDENTIFIER=\(bundle)",
    "MARKETING_VERSION=\(version)", "CURRENT_PROJECT_VERSION=\(build)",
    "CODE_SIGN_STYLE=Manual", "CODE_SIGN_IDENTITY=Apple Distribution",
    "PROVISIONING_PROFILE_SPECIFIER=Example profile",
  ],
  [
    "xcodebuild", "-exportArchive", "-archivePath", archive, "-exportPath", "<private>/export",
    "-exportOptionsPlist", "<private>/ExportOptions.plist",
  ],
]
for step in steps {
  print("Dry run only:", step)
}
print("TestFlight \(version) (\(build)): no archive, signing or upload performed.")
