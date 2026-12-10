import AppKit

/// What a file operation did, so it can be undone (⌘Z) and redone (⇧⌘Z).
///
/// Every operation boils down to *moves* (rename, move, trash = move into the
/// Trash, replace = trash the old item first) and *created* items (copies,
/// duplicates, new folders/files, archives, extracted files). Undo trashes the
/// created items and moves everything back; redo does the reverse.
final class FileChange {
    var moved: [(from: URL, to: URL)] = []
    var created: [URL] = []
    /// Where undo put the created items (so redo can bring them back).
    var createdInTrash: [(original: URL, trashed: URL)] = []
    var isEmpty: Bool { moved.isEmpty && created.isEmpty }
}

/// How to handle a name clash when copying or moving.
enum ClashChoice { case replace, keepBoth, skip, stop }

#if DEBUG
extension BrowserModel {
    /// Tests only: answer clash prompts without showing an alert.
    static var clashChoiceForTesting: ClashChoice?
}
#endif

extension BrowserModel {
    // MARK: Undo

    private func register(_ name: String, undo: @escaping () -> Void, redo: @escaping () -> Void) {
        guard let um = window?.undoManager else { return }
        um.registerUndo(withTarget: self) { model in
            undo()
            // Registered while undoing → goes on the redo stack (and vice versa).
            model.register(name, undo: redo, redo: undo)
        }
        um.setActionName(name)
    }

    func record(_ change: FileChange, as name: String) {
        guard !change.isEmpty else { return }
        register(name, undo: { [weak self] in self?.undo(change) }, redo: { [weak self] in self?.redo(change) })
    }

    private func undo(_ change: FileChange) {
        let fm = FileManager.default
        var errors: [String] = []
        change.createdInTrash = []
        for url in change.created.reversed() {
            var trashed: NSURL?
            do {
                try fm.trashItem(at: url, resultingItemURL: &trashed)
                if let t = trashed as URL? { change.createdInTrash.append((url, t)) }
            } catch { errors.append(error.localizedDescription) }
        }
        for step in change.moved.reversed() {
            do { try fm.moveItem(at: step.to, to: step.from) } catch { errors.append(error.localizedDescription) }
        }
        finishUndo(errors, select: change.moved.map(\.from))
    }

    private func redo(_ change: FileChange) {
        let fm = FileManager.default
        var errors: [String] = []
        for step in change.moved {
            do { try fm.moveItem(at: step.from, to: step.to) } catch { errors.append(error.localizedDescription) }
        }
        for item in change.createdInTrash {
            do { try fm.moveItem(at: item.trashed, to: item.original) } catch { errors.append(error.localizedDescription) }
        }
        finishUndo(errors, select: change.moved.map(\.to) + change.created)
    }

    private func finishUndo(_ errors: [String], select urls: [URL]) {
        if !errors.isEmpty { alertMessage = "Couldn't fully undo:\n" + errors.joined(separator: "\n") }
        let here = Set(urls.map(\.normalized)).filter { $0.deletingLastPathComponent().normalized == currentURL }
        reload()
        if !here.isEmpty { selection = here }
    }

    // MARK: Create / rename / trash

    func newFolder() {
        guard !isVirtual else { NSSound.beep(); return }
        let url = uniqueURL(named: "untitled folder", in: currentURL)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            afterCreate(url, name: "New Folder")
        } catch { alertMessage = error.localizedDescription }
    }

    func newFile() {
        guard !isVirtual else { NSSound.beep(); return }
        let url = uniqueURL(named: "untitled.txt", in: currentURL)
        if FileManager.default.createFile(atPath: url.path, contents: Data()) {
            afterCreate(url, name: "New File")
        } else {
            alertMessage = "Couldn't create a file in this folder."
        }
    }

    private func afterCreate(_ url: URL, name: String) {
        let change = FileChange()
        change.created = [url]
        record(change, as: name)
        if let item = FileItem(url: url) {
            itemsSortedBy = nil   // appended at the end: needs sorting
            items.append(item)
            selection = [item.id]
            beginRename(item)
        }
    }

    func commitRename() {
        guard let item = renameTarget else { return }
        renameTarget = nil
        let newName = renameText.trimmingCharacters(in: .whitespaces)
        guard !newName.isEmpty, newName != item.url.lastPathComponent else { return }
        guard !newName.contains("/") else { alertMessage = "Names can't contain “/”."; return }
        let dest = item.url.deletingLastPathComponent().appendingPathComponent(newName)
        // Changing only the letter case is allowed on case-insensitive disks.
        if FileManager.default.fileExists(atPath: dest.path),
           dest.path.lowercased() != item.url.path.lowercased() {
            alertMessage = "An item named “\(newName)” already exists here."
            return
        }
        do {
            try FileManager.default.moveItem(at: item.url, to: dest)
            let change = FileChange()
            change.moved = [(item.url, dest)]
            record(change, as: "Rename")
            selection = [dest.normalized]
            reload()
        } catch { alertMessage = error.localizedDescription }
    }

    /// Moves items to the Trash (undoable: ⌘Z puts them back).
    /// UserDefaults key: ask before moving things to the Trash (default on).
    nonisolated static let confirmTrashKey = "confirmTrash"

    /// Moves items to the Trash, after asking (unless turned off in Settings
    /// or with "Don't ask again"). Every way of trashing goes through here:
    /// ⌫ / ⌘⌫, the right-click menu, and dropping onto the sidebar's Trash.
    /// The question is a sheet on the window, so it doesn't block a drop.
    func trash(_ targets: [FileItem]) {
        guard !targets.isEmpty else { return }
        let defaults = UserDefaults.standard
        let ask = defaults.object(forKey: Self.confirmTrashKey) as? Bool ?? true
        guard ask, let window = window ?? NSApp.keyWindow else {
            performTrash(targets)
            return
        }
        let alert = NSAlert()
        alert.messageText = targets.count == 1
            ? "Delete “\(targets[0].name)”?"
            : "Delete \(targets.count) items?"
        alert.informativeText = targets.count == 1
            ? "It will be moved to the Trash. You can put it back with Undo (⌘Z)."
            : "They will be moved to the Trash. You can put them back with Undo (⌘Z)."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don't ask again"
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            if alert.suppressionButton?.state == .on {
                defaults.set(false, forKey: Self.confirmTrashKey)
            }
            self?.performTrash(targets)
        }
    }

    private func performTrash(_ targets: [FileItem]) {
        let change = FileChange()
        var errors: [String] = []
        for item in targets {
            var trashed: NSURL?
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: &trashed)
                if let t = trashed as URL? { change.moved.append((item.url, t)) }
            } catch { errors.append(error.localizedDescription) }
        }
        if !errors.isEmpty { alertMessage = errors.joined(separator: "\n") }
        record(change, as: "Move to Trash")
        selection.subtract(targets.map(\.id))
        reload()
    }

    /// Permanently deletes everything in the Trash (asks first; can't be undone).
    func emptyTrash() {
        let trash = Self.trashURL
        let contents: [URL]
        do {
            contents = try FileManager.default.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil)
        } catch {
            alertMessage = "LemonFile can't open the Trash. Turn on Full Disk Access in Settings → Permissions, then try again."
            return
        }
        guard !contents.isEmpty else { NSSound.beep(); return }
        let alert = NSAlert()
        alert.messageText = "Permanently erase \(contents.count) item\(contents.count == 1 ? "" : "s") in the Trash?"
        alert.informativeText = "You can't undo this action."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Empty Trash").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let errors = contents.compactMap { url -> String? in
            do { try FileManager.default.removeItem(at: url); return nil } catch { return error.localizedDescription }
        }
        if !errors.isEmpty { alertMessage = "Some items couldn't be deleted:\n" + errors.prefix(5).joined(separator: "\n") }
        window?.undoManager?.removeAllActions(withTarget: self)
        reload()
    }

    // MARK: Copy / move

    func duplicate(_ targets: [FileItem]) {
        transfer(targets.map(\.url), into: currentURL, move: false, name: "Duplicate")
    }

    func paste(into folder: URL? = nil) {
        guard !isVirtual || folder != nil else { NSSound.beep(); return }
        let urls = (NSPasteboard.general.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]) ?? []
        guard !urls.isEmpty else { return }
        let move = !Self.cutURLs.isEmpty && Set(Self.cutURLs) == Set(urls)
        if move { Self.cutURLs = [] }
        transfer(urls, into: folder ?? currentURL, move: move, name: move ? "Move" : "Paste")
    }

    /// Drag-and-drop into `folder`. Like Finder: moves within the same disk,
    /// copies to another disk, and ⌥ held while dropping always copies.
    /// Items already in that folder are ignored (dragging a file around its own
    /// folder must not duplicate it), as is dropping a folder into itself.
    @discardableResult
    func drop(_ urls: [URL], into folder: URL) -> Bool {
        let dest = folder.normalized
        guard dest != Self.recentsURL else { return false }
        let incoming = urls.map(\.normalized).filter { src in
            src.deletingLastPathComponent().normalized != dest
                && dest != src
                && !dest.path.hasPrefix(src.path + "/")
        }
        guard !incoming.isEmpty else { return false }
        if dest == Self.trashURL {
            trash(incoming.compactMap(FileItem.init(url:)))
            return true
        }
        let forceCopy = NSEvent.modifierFlags.contains(.option)
        let sameDisk = incoming.allSatisfy { Self.sameVolume($0, dest) }
        let move = !forceCopy && sameDisk
        if move {
            confirmMove(incoming, into: dest)
        } else {
            transfer(incoming, into: dest, move: false, name: "Copy")
        }
        return true
    }

    /// UserDefaults key: ask before moving dropped files (default on).
    nonisolated static let confirmMoveKey = "confirmMove"

    /// Drag-and-drop moves ask first, because a slip of the mouse can move a
    /// file somewhere unexpected. Copies (⌥ or another disk) don't ask:
    /// nothing leaves its place. Cut + Paste doesn't ask either (deliberate).
    private func confirmMove(_ urls: [URL], into dest: URL) {
        let ask = UserDefaults.standard.object(forKey: Self.confirmMoveKey) as? Bool ?? true
        guard ask, let window = window ?? NSApp.keyWindow else {
            transfer(urls, into: dest, move: true, name: "Move")
            return
        }
        let alert = NSAlert()
        let folderName = dest.displayName
        alert.messageText = urls.count == 1
            ? "Move “\(urls[0].displayName)” to “\(folderName)”?"
            : "Move \(urls.count) items to “\(folderName)”?"
        alert.informativeText = "You can move \(urls.count == 1 ? "it" : "them") back with Undo (⌘Z)."
        alert.addButton(withTitle: "Move")
        alert.addButton(withTitle: "Cancel")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don't ask again"
        // Shown after the drag finishes, so the drop itself isn't blocked.
        DispatchQueue.main.async {
            alert.beginSheetModal(for: window) { [weak self] response in
                guard response == .alertFirstButtonReturn else { return }
                if alert.suppressionButton?.state == .on {
                    UserDefaults.standard.set(false, forKey: Self.confirmMoveKey)
                }
                self?.transfer(urls, into: dest, move: true, name: "Move")
            }
        }
    }

    nonisolated static func sameVolume(_ a: URL, _ b: URL) -> Bool {
        let key: Set<URLResourceKey> = [.volumeIdentifierKey]
        guard let va = (try? a.resourceValues(forKeys: key))?.volumeIdentifier as? NSObject,
              let vb = (try? b.resourceValues(forKeys: key))?.volumeIdentifier as? NSObject
        else { return false }
        return va.isEqual(vb)
    }

    /// Copies or moves `urls` into `folder`: asks about name clashes
    /// (Replace / Keep Both / Skip / Stop), works off the main thread, shows
    /// progress for anything slow, and records the result for undo.
    func transfer(_ urls: [URL], into folder: URL, move: Bool, name: String) {
        let folder = folder.normalized
        var steps: [(src: URL, dst: URL)] = []
        var replaced: [URL] = []
        var applyToAll: ClashChoice?
        for (i, src) in urls.enumerated() {
            let sameFolder = src.deletingLastPathComponent().normalized == folder
            if sameFolder {
                if move { continue }
                // Copy into the same folder = duplicate ("name copy").
                steps.append((src, uniqueURL(named: src.lastPathComponent, in: folder, copySuffix: true)))
                continue
            }
            var dst = folder.appendingPathComponent(src.lastPathComponent)
            if FileManager.default.fileExists(atPath: dst.path) {
                var choice = applyToAll ?? .keepBoth
                #if DEBUG
                if let forced = Self.clashChoiceForTesting { choice = forced } else if applyToAll == nil {
                    choice = askAboutClash(dst, moving: move, remaining: urls.count - i, applyToAll: &applyToAll)
                }
                #else
                if applyToAll == nil { choice = askAboutClash(dst, moving: move, remaining: urls.count - i, applyToAll: &applyToAll) }
                #endif
                switch choice {
                case .stop: return
                case .skip: continue
                case .keepBoth: dst = uniqueURL(named: src.lastPathComponent, in: folder)
                case .replace: replaced.append(dst)
                }
            }
            steps.append((src, dst))
        }
        guard !steps.isEmpty else { return }

        let change = FileChange()
        // Replace = move the existing item to the Trash first (so undo restores it).
        for old in replaced {
            var trashed: NSURL?
            do {
                try FileManager.default.trashItem(at: old, resultingItemURL: &trashed)
                if let t = trashed as URL? { change.moved.append((old, t)) }
            } catch {
                alertMessage = "Couldn't replace “\(old.lastPathComponent)”: \(error.localizedDescription)"
                return
            }
        }

        let verb = move ? "Moving" : "Copying"
        let total = steps.count
        Task { [weak self] in
            // Only show progress if it takes a moment.
            let progressTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                self?.operation = OperationProgress(title: "\(verb) \(total) item\(total == 1 ? "" : "s")…", done: 0, total: total)
            }
            let results = await Task.detached(priority: .userInitiated) { () -> [(Int, String?)] in
                var results: [(Int, String?)] = []
                for (i, step) in steps.enumerated() {
                    do {
                        if move { try FileManager.default.moveItem(at: step.src, to: step.dst) }
                        else { try FileManager.default.copyItem(at: step.src, to: step.dst) }
                        results.append((i, nil))
                    } catch {
                        results.append((i, error.localizedDescription))
                    }
                    let done = i + 1
                    await MainActor.run { [weak self] in
                        if self?.operation != nil { self?.operation?.done = done }
                    }
                }
                return results
            }.value
            progressTask.cancel()
            guard let self else { return }
            self.operation = nil
            var errors: [String] = []
            for (i, error) in results {
                if let error { errors.append(error); continue }
                if move { change.moved.append((steps[i].src, steps[i].dst)) } else { change.created.append(steps[i].dst) }
            }
            if !errors.isEmpty { self.alertMessage = errors.joined(separator: "\n") }
            self.record(change, as: name)
            let landed = steps.map { $0.dst.normalized }.filter { $0.deletingLastPathComponent() == self.currentURL }
            self.reload()
            if !landed.isEmpty { self.selection = Set(landed) }
        }
    }

    private func askAboutClash(_ dst: URL, moving: Bool, remaining: Int, applyToAll: inout ClashChoice?) -> ClashChoice {
        let alert = NSAlert()
        alert.messageText = "An item named “\(dst.lastPathComponent)” already exists in “\(dst.deletingLastPathComponent().displayName)”."
        alert.informativeText = "Do you want to replace it with the one you're \(moving ? "moving" : "copying")? Replacing moves the existing item to the Trash."
        alert.addButton(withTitle: "Keep Both")
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Skip")
        alert.addButton(withTitle: "Stop")
        if remaining > 1 {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "Apply to all"
        }
        let choice: ClashChoice = switch alert.runModal() {
        case .alertFirstButtonReturn: .keepBoth
        case .alertSecondButtonReturn: .replace
        case .alertThirdButtonReturn: .skip
        default: .stop
        }
        if alert.suppressionButton?.state == .on, choice != .stop { applyToAll = choice }
        return choice
    }

    // MARK: Compress / extract

    static let archiveExtensions: Set<String> = ["zip", "tar", "tgz", "gz", "bz2", "tbz", "tbz2", "xz", "txz", "7z", "rar"]

    static func isArchive(_ item: FileItem) -> Bool {
        !item.isFolder && archiveExtensions.contains(item.url.pathExtension.lowercased())
    }

    /// Zips the items: "Name.zip" for one item, "Archive.zip" for several.
    func compress(_ targets: [FileItem]) {
        guard !targets.isEmpty else { return }
        let folder = targets[0].url.deletingLastPathComponent()
        let single = targets.count == 1
        let zipName = single ? targets[0].url.lastPathComponent + ".zip" : "Archive.zip"
        let dest = uniqueURL(named: zipName, in: folder)
        // ditto keeps macOS metadata for one item; zip handles several at once.
        // --keepParent only for folders: for a file it would also store the
        // name of the folder the file is in.
        let keep = targets[0].isDirectory ? ["--keepParent"] : []
        let (tool, args): (String, [String]) = single
            ? ("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc"] + keep + [targets[0].url.path, dest.path])
            : ("/usr/bin/zip", ["-r", "-q", "-y", dest.path] + targets.map(\.url.lastPathComponent))
        runTool("Compressing…", tool, args, cwd: folder, creates: dest, name: "Compress")
    }

    /// Extracts next to the archive. One top-level item lands directly; several
    /// go into a folder named after the archive (like Archive Utility).
    func extract(_ item: FileItem) {
        let folder = item.url.deletingLastPathComponent()
        var base = item.url.deletingPathExtension().lastPathComponent
        if base.lowercased().hasSuffix(".tar") { base = (base as NSString).deletingPathExtension }
        let staging = folder.appendingPathComponent(".lemonfile-extract-\(UUID().uuidString.prefix(8))")
        let ext = item.url.pathExtension.lowercased()
        let run: () async -> String?
        if ext == "rar" {
            // A RAR may be one part of a set (Name.part1.rar… or Name.rar +
            // Name.r00…): read all the parts together, starting from the first.
            let volumes: ArchiveExtractor.Volumes
            do { volumes = try ArchiveExtractor.rarVolumes(for: item.url) }
            catch { alertMessage = "Couldn't extract “\(item.name)”: \(error)"; return }
            base = volumes.baseName
            run = { await ArchiveExtractor.extract(volumes.urls, into: staging) }
        } else {
            let (tool, args): (String, [String]) = ext == "zip"
                ? ("/usr/bin/ditto", ["-x", "-k", item.url.path, staging.path])
                : ("/usr/bin/tar", ["-xf", item.url.path, "-C", staging.path])
            run = { await Self.run(tool, args, cwd: folder) }
        }
        do { try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false) }
        catch { alertMessage = error.localizedDescription; return }

        operation = OperationProgress(title: "Extracting “\(item.name)”…", done: 0, total: 0)
        Task { [weak self] in
            let error = await run()
            guard let self else { return }
            self.operation = nil
            let fm = FileManager.default
            if let error {
                try? fm.removeItem(at: staging)
                self.alertMessage = "Couldn't extract “\(item.name)”: \(error)"
                return
            }
            let contents = ((try? fm.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.lastPathComponent != "__MACOSX" }
            var result: URL
            if contents.count == 1, let only = contents.first {
                result = self.uniqueURL(named: only.lastPathComponent, in: folder)
                try? fm.moveItem(at: only, to: result)
                try? fm.removeItem(at: staging)
            } else {
                try? fm.removeItem(at: staging.appendingPathComponent("__MACOSX"))
                result = self.uniqueURL(named: base, in: folder)
                try? fm.moveItem(at: staging, to: result)
            }
            let change = FileChange()
            change.created = [result]
            self.record(change, as: "Extract")
            self.reload()
            if folder.normalized == self.currentURL { self.selection = [result.normalized] }
        }
    }

    private func runTool(_ title: String, _ tool: String, _ args: [String], cwd: URL, creates dest: URL, name: String) {
        operation = OperationProgress(title: title, done: 0, total: 0)
        Task { [weak self] in
            let error = await Self.run(tool, args, cwd: cwd)
            guard let self else { return }
            self.operation = nil
            if let error {
                try? FileManager.default.removeItem(at: dest)
                self.alertMessage = "\(name) failed: \(error)"
                return
            }
            let change = FileChange()
            change.created = [dest]
            self.record(change, as: name)
            self.reload()
            if cwd.normalized == self.currentURL { self.selection = [dest.normalized] }
        }
    }

    /// Runs a command-line tool off the main thread. Returns an error message, or nil.
    nonisolated static func run(_ tool: String, _ args: [String], cwd: URL) async -> String? {
        await Task.detached(priority: .userInitiated) { () -> String? in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = args
            p.currentDirectoryURL = cwd
            let err = Pipe()
            p.standardError = err
            p.standardOutput = FileHandle.nullDevice
            do { try p.run() } catch { return error.localizedDescription }
            p.waitUntilExit()
            guard p.terminationStatus == 0 else {
                let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return (msg?.isEmpty == false ? msg : nil) ?? "exit code \(p.terminationStatus)"
            }
            return nil
        }.value
    }

    // MARK: Tags

    /// Adds or removes a Finder tag on the items.
    func setTag(_ tag: String, on: Bool, for targets: [FileItem]) {
        for item in targets {
            var tags = item.tags
            if on { if !tags.contains(tag) { tags.append(tag) } } else { tags.removeAll { $0 == tag } }
            do { try (item.url as NSURL).setResourceValue(tags, forKey: .tagNamesKey) }
            catch { alertMessage = error.localizedDescription }
        }
        reload()
    }
}
