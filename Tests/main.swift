import Foundation

// Integration checks exercise the real bundled shell backend, without AppKit.
func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() {
        throw NSError(
            domain: "IntegrationTests", code: 1,
            userInfo: [NSLocalizedDescriptionKey: message])
    }
}

func command(_ executable: String, _ arguments: [String]) throws -> Data {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    try require(process.terminationStatus == 0, "Command failed: \(executable)")
    return data
}

func subjectHash(_ pem: URL) throws -> String {
    let data = try command(
        "/usr/bin/openssl", ["x509", "-in", pem.path, "-subject_hash_old", "-noout"])
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

func expectFailure(_ action: () throws -> Void) throws {
    do { try action() } catch { return }
    try require(false, "Expected an error")
}

do {
    let resources = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let fixture = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    let builder = ModuleBuilder(resourcesURL: resources)
    let destination = fixture.appendingPathComponent("output archive.zip")

    for name in ["ca.pem", "ca.der", "ใบรับรอง 'quoted' $name.der"] {
        try builder.build(
            certificate: fixture.appendingPathComponent(name), destination: destination)
        _ = try command("/usr/bin/unzip", ["-tq", destination.path])
        let metadata = try command("/usr/bin/unzip", ["-p", destination.path, "module.prop"])
        try require(
            String(decoding: metadata, as: UTF8.self).contains("author=Burp2Magisk"),
            "Wrong module metadata")
        let hash = try subjectHash(fixture.appendingPathComponent("ca.pem"))
        let cert = try command(
            "/usr/bin/unzip", ["-p", destination.path, "system/etc/security/cacerts/\(hash).0"])
        let canonical = try command(
            "/usr/bin/openssl",
            [
                "x509", "-in", fixture.appendingPathComponent("ca.pem").path,
                "-outform", "PEM",
            ])
        try require(cert == canonical, "Archive certificate changed")
    }

    let hash1 = try subjectHash(fixture.appendingPathComponent("ca.pem"))

    let plainProp = String(
        decoding: try command("/usr/bin/unzip", ["-p", destination.path, "module.prop"]),
        as: UTF8.self)
    try require(
        plainProp.contains("id=burp_ca_\(hash1)"),
        "Module id without a project should stay hash-only")

    // A project name produces its own module id, so the same certificate can be
    // installed for two projects at once without one overwriting the other.
    let projectDestination = fixture.appendingPathComponent("project.zip")
    try builder.build(
        certificate: fixture.appendingPathComponent("ca.pem"),
        project: "Client ABC Pentest", destination: projectDestination)
    let projectProp = String(
        decoding: try command("/usr/bin/unzip", ["-p", projectDestination.path, "module.prop"]),
        as: UTF8.self)
    try require(
        projectProp.contains("id=burp_ca_client_abc_pentest_\(hash1)"),
        "Project name should be slugged into the module id")
    try require(
        projectProp.contains("name=Burp CA - Client ABC Pentest (\(hash1))"),
        "Project name should appear in the module's display name")

    // A project name is attacker-controlled free text handed to a shell script;
    // it must never be able to inject shell syntax or corrupt module.prop's
    // one-key-per-line format by smuggling in a newline.
    let injectionMarker = fixture.appendingPathComponent("injection-marker")
    let injectedDestination = fixture.appendingPathComponent("injected.zip")
    try builder.build(
        certificate: fixture.appendingPathComponent("ca.pem"),
        project: "$(touch \(injectionMarker.path))\nid=evil", destination: injectedDestination)
    try require(
        !FileManager.default.fileExists(atPath: injectionMarker.path),
        "Project text must never be shell-evaluated")
    let injectedProp = String(
        decoding: try command("/usr/bin/unzip", ["-p", injectedDestination.path, "module.prop"]),
        as: UTF8.self)
    try require(
        injectedProp.filter { $0 == "\n" }.count == 6,
        "A newline embedded in the project name must not add an extra module.prop line")

    // A project that sanitizes away to nothing (symbols only) falls back to the
    // no-project module id rather than leaving a dangling separator.
    let emojiDestination = fixture.appendingPathComponent("emoji.zip")
    try builder.build(
        certificate: fixture.appendingPathComponent("ca.pem"),
        project: "🎯🎯🎯", destination: emojiDestination)
    let emojiProp = String(
        decoding: try command("/usr/bin/unzip", ["-p", emojiDestination.path, "module.prop"]),
        as: UTF8.self)
    try require(
        emojiProp.contains("id=burp_ca_\(hash1)"),
        "A project that sanitizes to nothing should fall back to the hash-only id")

    let existing = try Data(contentsOf: destination)
    for name in ["leaf.pem", "bundle.pem", "malformed.der", "missing.der"] {
        try expectFailure {
            try builder.build(
                certificate: fixture.appendingPathComponent(name), destination: destination)
        }
        let after = try Data(contentsOf: destination)
        try require(after == existing, "Failed conversion overwrote destination")
    }
    try expectFailure {
        try ModuleBuilder(resourcesURL: nil).build(
            certificate: fixture.appendingPathComponent("ca.pem"), destination: destination)
    }

    // Preview/inspection never writes any file and reports the same subject hash.
    let preview = try builder.inspect(certificate: fixture.appendingPathComponent("ca.pem"))
    try require(preview.hash == hash1, "Preview hash should match subject_hash_old")
    try require(preview.subject.contains("CN="), "Preview subject should include the CN")
    try require(!preview.expired, "Fixture CA certificate should not be expired")

    try expectFailure {
        _ = try builder.inspect(certificate: fixture.appendingPathComponent("leaf.pem"))
    }
    try expectFailure {
        _ = try builder.inspect(certificate: fixture.appendingPathComponent("malformed.der"))
    }
    try expectFailure {
        _ = try ModuleBuilder(resourcesURL: nil).inspect(
            certificate: fixture.appendingPathComponent("ca.pem"))
    }

    // ADB device parsing never shells out; verify it accepts only authorized, online devices.
    let devices = ADBInstaller.parseDevices(
        """
        * daemon not running; starting now at tcp:5037
        * daemon started successfully
        List of devices attached
        emulator-5554\tdevice\r
        1234567890ABCDEF\tunauthorized
        PQR\toffline

        """)
    try require(devices == [ADBInstaller.Device(serial: "emulator-5554")], "Wrong device parsing")
    try require(
        ADBInstaller.parseDevices("List of devices attached\n").isEmpty, "Expected no devices")

    // SavedCertStore persists copies independently of source files, formats titles, and deletes cleanly.
    let vault = SavedCertStore(
        directory: fixture.appendingPathComponent("vault", isDirectory: true))
    let fixedDate = Date(timeIntervalSince1970: 1_796_083_200)  // 2026-12-01 UTC
    let tempSource = fixture.appendingPathComponent("temp-ca.der")
    try FileManager.default.copyItem(at: fixture.appendingPathComponent("ca.der"), to: tempSource)
    let savedWithProject = try vault.save(
        from: tempSource, fileName: "cacert.der", project: "ClientA", now: fixedDate)
    try FileManager.default.removeItem(at: tempSource)
    try require(
        FileManager.default.fileExists(atPath: vault.fileURL(for: savedWithProject).path),
        "Saved cert copy must survive deletion of the original file")
    try require(
        savedWithProject.displayTitle == "cacert.der (ClientA) - 2026-12-01",
        "Unexpected display title: \(savedWithProject.displayTitle)")
    let savedNoProject = try vault.save(
        from: fixture.appendingPathComponent("ca.der"), project: "", now: fixedDate)
    try require(
        savedNoProject.displayTitle == "ca.der - 2026-12-01",
        "Unexpected no-project display title: \(savedNoProject.displayTitle)")
    try require(vault.list().count == 2, "Expected 2 saved certs")
    try vault.delete(id: savedWithProject.id)
    try require(vault.list().count == 1, "Delete should remove saved cert")
    try vault.clearAll()
    try require(vault.list().isEmpty, "Clear all should empty vault")

    // BurpCertFetcher URL normalization.
    try require(
        BurpCertFetcher.certURL(from: "127.0.0.1:8080")?.absoluteString
            == "http://127.0.0.1:8080/cert",
        "Expected /cert appended to host:port")
    try require(
        BurpCertFetcher.certURL(from: "http://localhost:8081/")?.absoluteString
            == "http://localhost:8081/cert",
        "Expected /cert appended to bare HTTP URL")
    try require(BurpCertFetcher.certURL(from: "   ") == nil, "Blank address must be rejected")

    // Burp .burp project detection from lsof -Fn output.
    let lsofSample = """
        p12345
        f12
        n/Applications/Burp Suite Professional.app/Contents/Resources/app/burpsuite_pro.jar
        f44
        n/Users/tester/Engagements/Acme Mobile 2026.burp
        f45
        n/Users/tester/Engagements/Acme Mobile 2026.burp.lock
        """
    try require(
        BurpCertFetcher.parseBurpProjectName(fromLsofOutput: lsofSample) == "Acme Mobile 2026",
        "Should extract project name from .burp open file")
    try require(
        BurpCertFetcher.parseBurpProjectName(fromLsofOutput: "p12345\nf1\nn/tmp/burp.jar\n") == nil,
        "Temporary Burp project without .burp file should return nil")

    print(
        "PASS: DER/PEM, Unicode/quoted paths, ZIP contents, "
            + "invalid/non-CA/bundle/missing input, missing resources, "
            + "destination preservation, certificate preview, ADB device parsing, "
            + "saved cert vault, Burp URL normalization"
    )
} catch {
    fputs("FAIL: \(error.localizedDescription)\n", stderr)
    exit(1)
}
