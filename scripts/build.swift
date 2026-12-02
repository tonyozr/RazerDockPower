#!/usr/bin/env swift
// Build tool for RazerDockPower. Usually called through the Makefile.
//
//   swift scripts/build.swift build            Debug build, development-signed (registered Macs only)
//   swift scripts/build.swift install          build + copy to /Applications + open
//   swift scripts/build.swift share            clean build + zip with INSTALL.md and LICENSE into dist/
//   swift scripts/build.swift release PROFILE  Developer ID archive + notarize + staple (needs Apple-approved DriverKit entitlements)
//   swift scripts/build.swift status           driver state, hub power properties, devices refused power, drutil
//   swift scripts/build.swift bump             increment CURRENT_PROJECT_VERSION (needed so macOS replaces an installed driver)
//   swift scripts/build.swift clean            remove build/ and dist/
//   swift scripts/build.swift signing          show the Team ID and bundle prefix the build will use
//
// Signing values are detected from the paid team signed in to Xcode and written to
// build/Signing.generated.xcconfig only while xcodebuild runs; project files keep placeholders. TEAM_ID and BUNDLE_PREFIX
// environment variables override them.

import Foundation
import IOKit

// MARK: - Paths

let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0], relativeTo: cwd).standardizedFileURL
let root = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let project = root.appendingPathComponent("RazerDockPower.xcodeproj").path
let buildDir = root.appendingPathComponent("build")
let derivedData = buildDir.appendingPathComponent("dd")
let distDir = root.appendingPathComponent("dist")
let debugApp = derivedData.appendingPathComponent("Build/Products/Debug/RazerDockPower.app")
let installedApp = URL(fileURLWithPath: "/Applications/RazerDockPower.app")
let scheme = "RazerDockPower"
let signingConfig = root.appendingPathComponent("Config/Signing.xcconfig")

// MARK: - Process helpers

struct Failure: Error, CustomStringConvertible { let description: String }

/// Runs a command. Output goes straight to the terminal unless `filter` is given,
/// in which case only lines for which it returns true are printed.
@discardableResult
func run(_ args: [String], filter: ((String) -> Bool)? = nil, allowFailure: Bool = false) throws -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = args
    process.currentDirectoryURL = root

    var pipe: Pipe?
    if filter != nil {
        pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
    }
    try process.run()
    if let pipe, let filter {
        var buffer = Data()
        let handle = pipe.fileHandleForReading
        while case let chunk = handle.availableData, !chunk.isEmpty {
            buffer.append(chunk)
            while let newline = buffer.firstIndex(of: 0x0A) {
                let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
                buffer.removeSubrange(buffer.startIndex...newline)
                if filter(line) { print(line) }
            }
        }
    }
    process.waitUntilExit()
    if process.terminationStatus != 0 && !allowFailure {
        throw Failure(description: "\(args.joined(separator: " ")) failed with status \(process.terminationStatus)")
    }
    return process.terminationStatus
}

/// Runs a command and returns its standard output.
func capture(_ args: [String], input: Data? = nil) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = args
    process.currentDirectoryURL = root
    let out = Pipe()
    process.standardOutput = out
    process.standardError = FileHandle.nullDevice
    let inPipe = input.map { _ in Pipe() }
    if let inPipe { process.standardInput = inPipe }
    try process.run()
    if let inPipe, let input {
        inPipe.fileHandleForWriting.write(input)
        try inPipe.fileHandleForWriting.close()
    }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

/// Keeps xcodebuild output readable: errors, warnings, signing and the final result.
let xcodebuildFilter: (String) -> Bool = { line in
    line.contains(": error:") || line.contains(": warning:") || line.contains("** BUILD")
        || line.contains("** ARCHIVE") || line.contains("** EXPORT")
        || line.contains("Signing Identity:") || line.contains("Provisioning Profile:")
}

func step(_ title: String) { print("\n==> \(title)") }

func dext(in app: URL) throws -> URL {
    let dir = app.appendingPathComponent("Contents/Library/SystemExtensions")
    guard let name = try FileManager.default.contentsOfDirectory(atPath: dir.path).first(where: { $0.hasSuffix(".dext") })
    else { throw Failure(description: "No .dext embedded in \(app.path)") }
    return dir.appendingPathComponent(name)
}

func plistValue(_ key: String, in plist: URL) throws -> String {
    try capture(["/usr/libexec/PlistBuddy", "-c", "Print \(key)", plist.path])
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

// MARK: - Signing configuration

struct Team { let id: String; let name: String; let isFree: Bool }

/// Teams of the accounts signed in to Xcode (Settings > Accounts).
func xcodeTeams() throws -> [Team] {
    let xml = try capture(["defaults", "export", "com.apple.dt.Xcode", "-"])
    guard let plist = try? PropertyListSerialization.propertyList(from: Data(xml.utf8), format: nil) as? [String: Any],
          let byAccount = plist["IDEProvisioningTeamByIdentifier"] as? [String: [[String: Any]]]
    else { return [] }
    var seen = Set<String>()
    return byAccount.values.flatMap { $0 }.compactMap { entry in
        guard let id = entry["teamID"] as? String, seen.insert(id).inserted else { return nil }
        return Team(id: id, name: entry["teamName"] as? String ?? id,
                    isFree: entry["isFreeProvisioningTeam"] as? Bool ?? false)
    }
}

/// Reads `KEY = value` lines, ignoring comments.
func readSigningConfig() -> [String: String] {
    guard let text = try? String(contentsOf: signingConfig, encoding: .utf8) else { return [:] }
    var values: [String: String] = [:]
    for line in text.split(separator: "\n") where !line.hasPrefix("//") {
        let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 2 { values[parts[0]] = parts[1] }
    }
    return values
}

/// "Jane Appleseed" -> "com.janeappleseed"
func derivedPrefix(for team: Team?) -> String {
    let name = (team?.name ?? "").lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    if !name.isEmpty { return "com.\(name)" }
    return "com.team\((team?.id ?? "local").lowercased())"
}

struct Signing { let teamID: String; let prefix: String; let teamName: String? }

/// Resolves the signing values for this build without writing them anywhere:
/// TEAM_ID / BUNDLE_PREFIX environment variables, then non-placeholder values in
/// Config/Signing.xcconfig, then the paid team signed in to Xcode (prefix "com.<team name>").
/// They are written to a temporary xcconfig for the build only, so project files keep placeholders.
func resolveSigning() throws -> Signing {
    let env = ProcessInfo.processInfo.environment
    let file = readSigningConfig()
    func value(_ envKey: String, _ fileKey: String, placeholder: String = "") -> String? {
        if let v = env[envKey], !v.isEmpty { return v }
        if let v = file[fileKey], !v.isEmpty, v != placeholder { return v }
        return nil
    }
    var teamID = value("TEAM_ID", "DEVELOPMENT_TEAM")
    let explicitPrefix = value("BUNDLE_PREFIX", "BUNDLE_PREFIX", placeholder: "com.example")

    let teams = (teamID == nil || explicitPrefix == nil) ? try xcodeTeams() : []
    if teamID == nil {
        let paid = teams.filter { !$0.isFree }
        switch paid.count {
        case 1:
            teamID = paid[0].id
        case 0:
            let free = teams.isEmpty ? "" : " Only free teams found: \(teams.map(\.id).joined(separator: ", ")) (DriverKit needs a paid team)."
            throw Failure(description: "No paid Apple Developer team signed in to Xcode (Settings > Accounts).\(free) Or set TEAM_ID=XXXXXXXXXX.")
        default:
            let list = paid.map { "  \($0.id)  \($0.name)" }.joined(separator: "\n")
            throw Failure(description: "Several paid teams found, pick one with TEAM_ID=...:\n\(list)")
        }
    }
    let team = teams.first { $0.id == teamID }
    return Signing(teamID: teamID!, prefix: explicitPrefix ?? derivedPrefix(for: team), teamName: team?.name)
}

/// Config/Signing.xcconfig optionally includes this file. It exists only while xcodebuild runs.
let generatedSigningConfig = buildDir.appendingPathComponent("Signing.generated.xcconfig")

/// Writes the signing values for the duration of `body`, then deletes them again.
@discardableResult
func withSigning<T>(_ signing: Signing, _ body: () throws -> T) throws -> T {
    try FileManager.default.createDirectory(at: buildDir, withIntermediateDirectories: true)
    let text = "// Temporary, written by scripts/build.swift for one build and deleted afterwards.\n"
        + "DEVELOPMENT_TEAM = \(signing.teamID)\nBUNDLE_PREFIX = \(signing.prefix)\n"
    try text.write(to: generatedSigningConfig, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: generatedSigningConfig) }
    return try body()
}

func printSigning(_ signing: Signing) {
    print("DEVELOPMENT_TEAM = \(signing.teamID)\(signing.teamName.map { "  (\($0))" } ?? "")")
    print("BUNDLE_PREFIX    = \(signing.prefix)")
}

// MARK: - Commands

func build(clean: Bool = false) throws {
    let signing = try resolveSigning()
    step("Building Debug (development signing)")
    printSigning(signing)
    var args = ["xcodebuild", "-project", project, "-scheme", scheme, "-configuration", "Debug",
                "-destination", "generic/platform=macOS",
                "-derivedDataPath", derivedData.path,
                "-allowProvisioningUpdates", "-allowProvisioningDeviceRegistration"]
    if clean { args.append("clean") }
    args.append("build")
    try withSigning(signing) { try run(args, filter: xcodebuildFilter) }

    step("Verifying signature")
    try run(["codesign", "--verify", "--deep", "--strict", debugApp.path])
    let driver = try dext(in: debugApp)
    let version = try plistValue("CFBundleShortVersionString", in: driver.appendingPathComponent("Info.plist"))
    let build = try plistValue("CFBundleVersion", in: driver.appendingPathComponent("Info.plist"))
    print("OK  \(driver.lastPathComponent)  \(version) (\(build))")
    print("App: \(debugApp.path)")
}

func install() throws {
    try build()
    step("Installing to /Applications")
    _ = try run(["pkill", "-x", "RazerDockPower"], allowFailure: true)
    try run(["ditto", debugApp.path, installedApp.path])
    // ditto updates the files but not the bundle's own date, so Finder/Dock keep a cached icon.
    try run(["touch", installedApp.path])
    try run(["/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
             "-f", installedApp.path])
    try run(["open", installedApp.path])
    print("""
    Opened \(installedApp.path).
    Click "Install driver", approve it in System Settings if asked, then replug the dock.
    Check with: make status
    """)
}

func share() throws {
    try build(clean: true)

    step("Macs this build is provisioned for")
    let driver = try dext(in: debugApp)
    let profile = try capture(["security", "cms", "-D", "-i", driver.appendingPathComponent("embedded.provisionprofile").path])
    let devices = try capture(["plutil", "-extract", "ProvisionedDevices", "json", "-o", "-", "-"], input: Data(profile.utf8))
    print(devices.isEmpty ? "(could not read ProvisionedDevices)" : devices)

    step("Packing")
    let version = try plistValue("CFBundleShortVersionString", in: debugApp.appendingPathComponent("Contents/Info.plist"))
    let stage = FileManager.default.temporaryDirectory.appendingPathComponent("RazerDockPower-\(UUID().uuidString)")
    let folder = stage.appendingPathComponent("RazerDockPower")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: stage) }
    try run(["ditto", debugApp.path, folder.appendingPathComponent("RazerDockPower.app").path])
    try FileManager.default.copyItem(at: root.appendingPathComponent("scripts/INSTALL.md"),
                                     to: folder.appendingPathComponent("INSTALL.md"))
    try FileManager.default.copyItem(at: root.appendingPathComponent("LICENSE"),
                                     to: folder.appendingPathComponent("LICENSE"))
    try FileManager.default.createDirectory(at: distDir, withIntermediateDirectories: true)
    let zip = distDir.appendingPathComponent("RazerDockPower-\(version).zip")
    try? FileManager.default.removeItem(at: zip)
    try run(["ditto", "-c", "-k", "--keepParent", folder.path, zip.path])
    print("Ready: \(zip.path)")
}

func release(notaryProfile: String) throws {
    let signing = try resolveSigning()
    printSigning(signing)
    let archive = buildDir.appendingPathComponent("RazerDockPower.xcarchive")
    let export = buildDir.appendingPathComponent("export")
    try? FileManager.default.removeItem(at: archive)
    try? FileManager.default.removeItem(at: export)

    step("Archiving Release")
    try withSigning(signing) {
        try run(["xcodebuild", "-project", project, "-scheme", scheme, "-configuration", "Release",
                 "-destination", "generic/platform=macOS",
                 "-archivePath", archive.path, "-allowProvisioningUpdates", "archive"], filter: xcodebuildFilter)
    }

    step("Exporting with Developer ID")
    let exportOptions = buildDir.appendingPathComponent("ExportOptions.plist")
    try? FileManager.default.removeItem(at: exportOptions)
    try FileManager.default.copyItem(at: root.appendingPathComponent("scripts/ExportOptions.plist"), to: exportOptions)
    try run(["/usr/libexec/PlistBuddy", "-c", "Add :teamID string \(signing.teamID)", exportOptions.path])
    try run(["xcodebuild", "-exportArchive", "-archivePath", archive.path,
             "-exportOptionsPlist", exportOptions.path,
             "-exportPath", export.path, "-allowProvisioningUpdates"], filter: xcodebuildFilter)

    let app = export.appendingPathComponent("RazerDockPower.app")
    step("Driver entitlements (must contain driverkit + transport.usb idVendor 8457)")
    print(try capture(["codesign", "-d", "--entitlements", "-", "--xml", try dext(in: app).path]))
    try run(["codesign", "--verify", "--deep", "--strict", "--verbose=2", app.path])

    step("Notarizing")
    let zip = buildDir.appendingPathComponent("RazerDockPower-notarize.zip")
    try run(["ditto", "-c", "-k", "--keepParent", app.path, zip.path])
    try run(["xcrun", "notarytool", "submit", zip.path, "--keychain-profile", notaryProfile, "--wait"])
    try run(["xcrun", "stapler", "staple", app.path])
    try run(["spctl", "-a", "-vv", app.path])
    try? FileManager.default.removeItem(at: zip)
    print("Ready: \(app.path)")
}

func status() throws {
    step("Driver extension")
    let extensions = try capture(["systemextensionsctl", "list"])
        .split(separator: "\n").filter { $0.contains("RazerDockPower") }
    print(extensions.isEmpty ? "not installed" : extensions.joined(separator: "\n"))

    step("Dock hubs (VIA Labs 2109:2822 / 2109:2817)")
    var iterator: io_iterator_t = 0
    IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator)
    var starved: [String] = []
    while case let service = IOIteratorNext(iterator), service != 0 {
        defer { IOObjectRelease(service) }
        func int(_ key: String) -> Int? {
            (IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? NSNumber)?.intValue
        }
        var nameBuffer = [CChar](repeating: 0, count: 128)
        IORegistryEntryGetName(service, &nameBuffer)
        let name = String(cString: nameBuffer)
        let vid = int("idVendor") ?? 0, pid = int("idProduct") ?? 0
        let id = String(format: "%04x:%04x", vid, pid)
        if vid == 0x2109 && (pid == 0x2822 || pid == 0x2817) {
            let wake = int("kUSBWakePortCurrentLimit").map { "\($0) mA" } ?? "default (500 mA)"
            print("\(name)  \(id)  port limit: \(wake)")
        }
        if let failed = int("kUSBFailedRequestedPower") {
            starved.append("\(name)  \(id)  asked for \(failed) mA")
        }
    }
    IOObjectRelease(iterator)

    step("Devices refused power")
    print(starved.isEmpty ? "none" : starved.joined(separator: "\n"))

    step("Optical drives (drutil list)")
    print(try capture(["drutil", "list"]))
}

func bump() throws {
    let pbxproj = root.appendingPathComponent("RazerDockPower.xcodeproj/project.pbxproj")
    var text = try String(contentsOf: pbxproj, encoding: .utf8)
    let regex = try NSRegularExpression(pattern: "CURRENT_PROJECT_VERSION = (\\d+);")
    let range = NSRange(text.startIndex..., in: text)
    guard let match = regex.firstMatch(in: text, range: range),
          let current = Int((text as NSString).substring(with: match.range(at: 1)))
    else { throw Failure(description: "CURRENT_PROJECT_VERSION not found") }
    text = regex.stringByReplacingMatches(in: text, range: range,
                                          withTemplate: "CURRENT_PROJECT_VERSION = \(current + 1);")
    try text.write(to: pbxproj, atomically: true, encoding: .utf8)
    print("CURRENT_PROJECT_VERSION \(current) -> \(current + 1)")
}

func clean() throws {
    for dir in [buildDir, distDir] where FileManager.default.fileExists(atPath: dir.path) {
        try FileManager.default.removeItem(at: dir)
        print("removed \(dir.path)")
    }
}

func usage() -> Never {
    print("usage: swift scripts/build.swift build | install | share | release <notary-profile> | status | bump | clean | signing")
    exit(2)
}

// MARK: - Main

let args = Array(CommandLine.arguments.dropFirst())
do {
    switch args.first {
    case "build": try build()
    case "install": try install()
    case "share": try share()
    case "release":
        guard args.count > 1 else { usage() }
        try release(notaryProfile: args[1])
    case "status": try status()
    case "bump": try bump()
    case "clean": try clean()
    case "signing": printSigning(try resolveSigning())
    default: usage()
    }
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
