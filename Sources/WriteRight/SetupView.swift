import AppKit
import SwiftUI
import WriteRightCore

/// The first-run screen. WriteRight needs one permission, and it is a broad one. Before sending
/// anybody to System Settings, this screen says what the permission allows, what WriteRight does
/// with it and what it never does. Declining is an ordinary button, not a hidden one.
struct SetupView: View {
    var systemVersion: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
    let onAllow: () -> Void
    let onDecline: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // In a window with room to spare the text stands in the middle of it; in a small one
            // it starts at the top and scrolls.
            GeometryReader { area in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        introduction
                        systemPrompt
                        promises
                    }
                    .frame(maxWidth: 580, alignment: .leading)
                    .padding(.horizontal, Design.margin)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: area.size.height)
                }
            }
            Divider()
            actions
        }
    }

    private var introduction: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 52, height: 52)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(PermissionGuide.title)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(PermissionGuide.introduction)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var systemPrompt: some View {
        GroupBox {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "hand.raised")
                    .font(.system(size: 17))
                    .foregroundStyle(.orange)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(PermissionGuide.permissionTitle)
                        .font(.headline)
                    Text(PermissionGuide.systemPrompt(for: systemVersion))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(6)
            .accessibilityElement(children: .combine)
        }
    }

    private var promises: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 9) {
                promiseList(
                    title: PermissionGuide.doesTitle,
                    items: PermissionGuide.does,
                    symbol: "checkmark.circle.fill",
                    color: .green
                )
                Divider()
                promiseList(
                    title: PermissionGuide.neverTitle,
                    items: PermissionGuide.never,
                    symbol: "minus.circle.fill",
                    color: .secondary
                )
                Divider()
                Text(Self.openSource)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(6)
        }
    }

    /// The note with the address of the project page as a link in it.
    private static var openSource: AttributedString {
        var page = AttributedString(PermissionGuide.sourcePageName)
        page.link = PermissionGuide.sourcePageURL
        return AttributedString(PermissionGuide.openSourceNote + " ") + page
    }

    private func promiseList(title: String, items: [String], symbol: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(items, id: \.self) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: symbol)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(color)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    Text(item)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var actions: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(PermissionGuide.declineNote)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            Button(PermissionGuide.declineButton, action: onDecline)
                .keyboardShortcut(.cancelAction)
            Button(PermissionGuide.allowButton, action: onAllow)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
        .controlSize(.large)
        .padding(.horizontal, Design.margin)
        .padding(.vertical, 12)
    }
}
