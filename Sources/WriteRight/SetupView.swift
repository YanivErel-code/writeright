import AppKit
import SwiftUI
import WriteRightCore

/// The first-run screen. WriteRight needs one permission, and macOS asks for it in alarming words.
/// Before sending anybody there, this screen says what macOS is about to show, what WriteRight does
/// with the access and what it never does. Declining is an ordinary button, not a hidden one.
struct SetupView: View {
    var systemVersion: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
    let onAllow: () -> Void
    let onDecline: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    introduction
                    systemPrompt
                    promises
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(.horizontal, Design.margin)
                .padding(.top, 22)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity)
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
                .frame(width: 56, height: 56)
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
                Image(systemName: "exclamationmark.bubble")
                    .font(.system(size: 17))
                    .foregroundStyle(.orange)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("What macOS will ask")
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
            VStack(alignment: .leading, spacing: 12) {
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
                Text(PermissionGuide.openSource)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .padding(6)
        }
    }

    private func promiseList(title: String, items: [String], symbol: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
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
        .padding(.vertical, 14)
    }
}
