import AppKit
import SwiftUI
import UniformTypeIdentifiers

// ---------------------------------------------------------------------------
// A pretend Finder window with pretend files. It is what a request works on,
// in the preview and beside the live overlay: no real file is ever touched.
// ---------------------------------------------------------------------------

/// What lies on the pretend desktop.
struct Desk: Equatable {
    var hasReceipts = true
    var areReceiptsSelected = false
    /// Nil while there is no new folder.
    var folderName: String?
    var isNamingFolder = false
    var areReceiptsMoved = false
}

/// A place in the practice window that a request clicks.
enum PracticeSpot: Sendable {
    case newFolder, folder, folderName, budget

    /// From the top left corner of the window's content.
    var point: CGPoint {
        switch self {
        case .newFolder: PracticeFinder.newFolderButton
        case .folder: CGPoint(x: 225, y: 90)
        case .folderName: CGPoint(x: 225, y: 124)
        case .budget: CGPoint(x: 225, y: 190)
        }
    }
}

struct PracticeFinder: View {
    var desk: Desk
    /// False in a real window, which has its own.
    var drawsTrafficLights = true

    static let size = CGSize(width: 600, height: 360)
    static let newFolderButton = CGPoint(x: 520, y: 22)

    private struct File: Identifiable {
        let id: String
        let isReceipt: Bool
    }

    private var files: [File] {
        let receipts = (1...4).map { File(id: "Q3-receipt-0\($0).pdf", isReceipt: true) }
        let others = ["Budget 2027.pdf", "Trip notes.pdf", "Invoice-Acme.pdf"].map { File(id: $0, isReceipt: false) }
        return (desk.hasReceipts && !desk.areReceiptsMoved ? receipts : []) + others
    }

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            HStack(spacing: 0) {
                sidebar
                Divider()
                fileGrid
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(nsColor: .windowBackgroundColor))
        .animation(.smooth(duration: 0.4), value: desk)
    }

    private var titleBar: some View {
        HStack(spacing: 8) {
            ForEach([Color.red, .yellow, .green], id: \.self) { dotColor in
                Circle().fill(dotColor.opacity(drawsTrafficLights ? 0.9 : 0)).frame(width: 12, height: 12)
            }
            Image(systemName: "chevron.left").foregroundStyle(.secondary).padding(.leading, 14)
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            Text("Desktop").font(.headline).padding(.leading, 6)
            Text("Practice").font(.caption).foregroundStyle(.secondary)
            Spacer()
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .frame(width: Self.size.width, height: 44)
        .overlay(alignment: .topLeading) {
            Image(systemName: "folder.badge.plus")
                .foregroundStyle(.secondary)
                .help("New Folder")
                .position(Self.newFolderButton)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Favorites").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Label("AirDrop", systemImage: "airplayaudio")
            Label("Recents", systemImage: "clock")
            Label("Applications", systemImage: "square.grid.2x2")
            Label("Desktop", systemImage: "menubar.dock.rectangle")
                .padding(.vertical, 3).padding(.horizontal, 6)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                .padding(.horizontal, -6)
            Label("Documents", systemImage: "doc")
            Label("Downloads", systemImage: "arrow.down.circle")
            Spacer()
        }
        .font(.callout)
        .labelStyle(SidebarLabelStyle())
        .padding(14)
        .frame(width: 160, alignment: .leading)
    }

    private var fileGrid: some View {
        let columns = Array(repeating: GridItem(.fixed(92), spacing: 8), count: 4)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
            if let folderName = desk.folderName {
                fileTile(
                    name: folderName, icon: MockIcons.folder,
                    isHighlighted: desk.isNamingFolder || desk.areReceiptsMoved)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
            ForEach(files) { file in
                fileTile(
                    name: file.id, icon: MockIcons.pdfDocument,
                    isHighlighted: file.isReceipt && desk.areReceiptsSelected)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func fileTile(name: String, icon: NSImage, isHighlighted: Bool) -> some View {
        VStack(spacing: 4) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 46, height: 46)
                .padding(4)
                .background(
                    RoundedRectangle(cornerRadius: 8).fill(isHighlighted ? Color.primary.opacity(0.1) : .clear)
                )
            Text(name)
                .font(.caption)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 4)
                .background(
                    RoundedRectangle(cornerRadius: 4).fill(isHighlighted ? Color.accentColor : .clear)
                )
                .foregroundStyle(isHighlighted ? .white : .primary)
        }
        .frame(width: 92)
    }
}

private struct SidebarLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 7) {
            configuration.icon.foregroundStyle(Color.accentColor).frame(width: 16)
            configuration.title
        }
    }
}
